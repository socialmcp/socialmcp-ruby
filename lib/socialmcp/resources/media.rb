# frozen_string_literal: true

require "tempfile"

module SocialMCP
  module Resources
    class Media < Base
      IMAGE_LIMIT = 5 * 1024 * 1024
      TYPES = {
        "jpg" => "image/jpeg", "jpeg" => "image/jpeg", "png" => "image/png", "webp" => "image/webp",
        "gif" => "image/gif", "mp4" => "video/mp4", "m4v" => "video/mp4", "mov" => "video/quicktime"
      }.freeze
      # Types that say nothing about the file (browsers send these for .mov and .mp4 often enough).
      GENERIC_TYPES = ["", "application/octet-stream", "binary/octet-stream"].freeze
      # Each video part, and putting the video together, gets this long (or the client's timeout if
      # longer) unless the upload has its own timeout: slow uplinks need minutes for a part.
      PART_TIMEOUT = 600

      # Add an image or video from a public https link (Dropbox and Google Drive share links work too).
      # @return [SocialMCP::Media]
      def create(url:, alt: nil, request_options: {})
        body = { url: url }
        body[:alt] = alt unless alt.nil?
        SocialMCP::Media.new(request(:post, "/media", body: body, request_options: request_options))
      end

      # Upload an image (JPG, PNG, WebP, GIF up to 5 MB) or a video (MP4 or MOV up to 1 GB) and get
      # its media id for posts.create. Videos are sent in parts straight from disk, so large files
      # never sit in memory.
      #
      #   video = client.media.upload("demo.mp4", alt: "A 30-second demo of dark mode")
      #   client.posts.create(parts: [{ text: "Dark mode is here", media_ids: [video.id] }])
      #
      # @param file [String, Pathname, IO, StringIO, ActionDispatch::Http::UploadedFile] a path or
      #   anything readable
      # @param alt [String, nil] what the image or video shows, for people who can't see it
      # @param filename [String, nil] defaults to the file's name
      # @param content_type [String, nil] defaults from the file name (jpg, png, webp, gif, mp4, mov)
      # @return [SocialMCP::Media]
      def upload(file, alt: nil, filename: nil, content_type: nil, request_options: {})
        src = Source.new(file, filename: filename, content_type: content_type)
        begin
          raise Error, "#{src.name} is empty (0 bytes): there is nothing to upload." unless src.size.positive?

          if !src.type.start_with?("video/") && src.size <= IMAGE_LIMIT
            upload_image(src, alt, request_options)
          else
            upload_in_parts(src, alt, request_options)
          end
        ensure
          src.close
        end
      end

      private

      def upload_image(src, alt, request_options)
        boundary = "socialmcp-#{SecureRandom.hex(16)}"
        body = String.new(encoding: Encoding::BINARY)
        name = src.name.gsub(/[\r\n]/, "").gsub('"', "%22").b
        body << "--#{boundary}\r\n"
        body << %(Content-Disposition: form-data; name="file"; filename="#{name}"\r\n)
        body << "Content-Type: #{src.type}\r\n\r\n"
        body << src.read_all << "\r\n"
        unless alt.nil?
          body << "--#{boundary}\r\n"
          body << %(Content-Disposition: form-data; name="alt"\r\n\r\n)
          body << alt.to_s.dup.force_encoding(Encoding::BINARY) << "\r\n"
        end
        body << "--#{boundary}--\r\n"
        form = { content_type: "multipart/form-data; boundary=#{boundary}", body: body }
        SocialMCP::Media.new(request(:post, "/media", form: form, request_options: request_options))
      end

      def upload_in_parts(src, alt, request_options)
        up = @client.uploads.create(size: src.size, alt: alt, request_options: request_options)
        check_upload(up, src.size)
        part_options = { timeout: [@client.timeout, PART_TIMEOUT].max }.merge(request_options || {})
        (1..up.parts).each do |n|
          start = (n - 1) * up.part_size
          length = [up.part_size, src.size - start].min
          request(:put, "", url: "#{up.upload_url}/parts/#{n}", raw: -> { src.part(start, length) },
                            raw_size: length, request_options: part_options)
        end
        SocialMCP::Media.new(request(:post, "", url: "#{up.upload_url}/complete", request_options: part_options))
      end

      # The upload link must be for this file: its parts have to cover it exactly, or the video would
      # be cut or padded.
      def check_upload(upload, size)
        part_size = upload[:part_size]
        parts = upload[:parts]
        fits = upload[:size] == size && part_size.is_a?(Integer) && part_size.positive? &&
               parts.is_a?(Integer) && parts == (size + part_size - 1) / part_size
        return if fits

        raise Error, "The upload link doesn't fit this file (#{size} bytes): it is for " \
                     "#{upload[:size].inspect} bytes in #{parts.inspect} parts of #{part_size.inspect}. " \
                     "Nothing was sent."
      end

      # @api private
      # What media.upload reads from: a path or an IO, seekable so a part can be sent again.
      class Source
        attr_reader :size, :name, :type

        def initialize(file, filename:, content_type:)
          if file.is_a?(String) || (defined?(Pathname) && file.is_a?(Pathname))
            @io = File.open(file.to_s, "rb")
            @owned = true
          elsif file.respond_to?(:read)
            @io = seekable(file)
          else
            raise ArgumentError, "media.upload takes a file path or an IO, not #{file.class}"
          end
          @size = @io.size
          @name = filename || name_of(file)
          @type = type_of(file, content_type)
        end

        def read_all
          @io.rewind
          (@io.read || "").b
        end

        def part(start, length)
          PartReader.new(@io, start, length)
        end

        def close
          return unless @owned
          # A Tempfile we spooled to: delete it now, not when GC gets to it (it can be 1 GB).
          return @io.close! if @io.is_a?(Tempfile)

          @io.close unless @io.closed?
        end

        private

        def seekable(file)
          io = file.respond_to?(:to_io) ? file.to_io : file
          return io if io.respond_to?(:seek) && io.respond_to?(:size)

          # A stream we can't rewind: copy it to disk first, never into memory.
          @owned = true
          tmp = Tempfile.new("socialmcp-upload", binmode: true)
          IO.copy_stream(file, tmp)
          tmp.rewind
          tmp
        end

        def name_of(file)
          return File.basename(file.to_s) if file.is_a?(String) || (defined?(Pathname) && file.is_a?(Pathname))
          return file.original_filename.to_s if file.respond_to?(:original_filename) && file.original_filename
          return File.basename(file.path) if file.respond_to?(:path) && file.path

          "file"
        end

        # The type given, or the upload's own (a Rails upload has one), unless it's generic: then the
        # file name decides, so a .mov a browser called application/octet-stream is sent as a video.
        def type_of(file, given)
          given ||= file.content_type if file.respond_to?(:content_type) && file.content_type.is_a?(String)
          given = given.to_s.strip
          return given unless GENERIC_TYPES.include?(given.downcase)

          TYPES.fetch(File.extname(@name).delete(".").downcase, "application/octet-stream")
        end
      end

      # @api private
      # Reads +length+ bytes from +start+ of an IO, for one upload part.
      class PartReader
        def initialize(io, start, length)
          @io = io
          @io.seek(start)
          @remaining = length
        end

        def read(length = nil, outbuf = nil)
          if @remaining <= 0
            outbuf&.clear
            return length ? nil : String.new(encoding: Encoding::BINARY)
          end

          n = length ? [length, @remaining].min : @remaining
          data = @io.read(n, outbuf)
          return nil if data.nil?

          @remaining -= data.bytesize
          data
        end
      end
    end
  end
end
