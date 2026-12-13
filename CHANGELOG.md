# Changelog

## Unreleased

- X Articles: `posts.create(article: { title:, cover: }, text:)` publishes the text (Markdown) as a long-form post on X (`cover` is optional). `Part#article` does the same on a part, for `posts.update` and `overrides`.
- `Post#kind` can be `article`; `NetworkInfo` has `articles` and `documents`; an account's `x` has `allows_articles`.

## 0.1.0

First release: posts (create, list, get, update, cancel, retry, delete), media and video uploads, accounts, networks, posting slots, settings, login links. Typed errors, safe retries with idempotency keys, lazy auto-paging, `updated_since` to catch every post that changed since you last looked, RBS signatures.
