# BandTools API Ruby Example

[![CI](https://github.com/bandtools-app/bandtools-api-ruby-example/actions/workflows/ci.yml/badge.svg)](https://github.com/bandtools-app/bandtools-api-ruby-example/actions/workflows/ci.yml)

This repository contains example Ruby code for authenticating with and using the BandTools REST API.
It is intended as a practical starting point for developers who want to build their own integrations with BandTools.
This is example code rather than an official SDK. The [BandTools API reference](https://bandtools.app/help/api) remains the source of truth for supported endpoints, request formats, and response formats.

## Installation

Use Ruby 3.4 or newer.

```bash
bundle install
```

The client itself uses only the Ruby standard library. The development dependencies install `minitest`, `rake`, `rubocop`, and `rubocop-minitest`.

## Usage

Create a client with a BandTools API token. In a real integration, load the token from your environment or secret manager rather than hard-coding it.
The API endpoint can also be passed in; this example uses `BANDTOOLS_API_URL` when present and falls back to the production API URL.

```ruby
require "bandtools"

client = BandTools::Client.new(
  api_token: ENV.fetch("BANDTOOLS_API_TOKEN"),
  base_url: ENV.fetch("BANDTOOLS_API_URL", BandTools::Client::DEFAULT_BASE_URL)
)
```

The client is organised by resource area:

```ruby
client.subscribers
client.account
client.newsletters
client.media_library
client.automatic_newsletters
client.webhooks
```

### Subscribers

List, create, fetch, delete, and import subscribers.

```ruby
subscribers = client.subscribers.list(
  per_page: 25,
  sort: "subscribed_recent",
  filter: "confirmed"
)
puts subscribers

subscriber = client.subscribers.add("fan@example.com")
subscriber_id = subscriber.dig("data", "id")

same_subscriber = client.subscribers.get(subscriber_id)
puts same_subscriber

client.subscribers.delete(subscriber_id)
```

Remove chosen subscribers in one request by passing up to 500 subscriber IDs
(each subscriber's `email_address_hash`). IDs that are not on the list are
returned in `data.not_found` rather than failing the request. This is limited
to 30 requests per credential per hour.

```ruby
result = client.subscribers.bulk_delete(["c3f9b6…", "a81d0e…"])
puts result.dig("data", "removed"), result.dig("data", "not_found")
```

Bulk imports can be sent as JSON or uploaded from a CSV file:

```ruby
import_job = client.subscribers.import_emails(
  [
    "first@example.com",
    "second@example.com"
  ]
)

csv_import_job = client.subscribers.import_csv("subscribers.csv")

status = client.subscribers.import(import_job.dig("data", "id"))
puts status
```

Once an import has completed, `data.left_out_rows_count` gives the number of
rows left unprocessed because the list reached its subscriber limit. It is zero
if the import reached the end, and null until then. These rows are separate from
`data.skipped_count`, which counts addresses such as duplicates.

Creating a subscriber can return `sending_paused` (422) or
`confirmation_limit_reached` (429) when a confirmation email needs to be sent.
Confirmation emails are queued, so they may take a while to arrive.

Each account can request five confirmation emails an hour, and ten in 24 hours,
for the same address. Web additions, API requests and imports all count. New
accounts also have a daily allowance. At either limit the subscriber isn't
added. Wait for the number of seconds in the error's
`retry_after` before trying again.

Search by email address with `q`, list the newsletters a subscriber has
received, and review subscriber activity. Activity responses include totals for
each action in `meta.counts`.

```ruby
matches = client.subscribers.list(q: "example.com")
received = client.subscribers.deliveries(subscriber_id, sort: "sent_asc")
activity = client.subscribers.activity(action: "Unsubscribed")
puts matches, received, activity.dig("meta", "counts")
```

Export confirmed subscribers as JSON (an array of hashes) or CSV (a string).
Exports are limited to three per account per hour.

```ruby
exported = client.subscribers.export
csv = client.subscribers.export(format: "csv")
```

### Account Settings

Read and update account, app, newsletter, theme, page design, and confirmation email settings.

To recognise an account, store its permanent `data.account_id`, such as
`acct_3f9c1b7e2a5d4c8096e1f0a7b2d43c58`. It never changes and is never given to
another account. Keep the exact value and don't rely on its format. Don't use
`data.id` for this: it is the same as `data.username`, which can change and then
be taken by another account.

```ruby
account = client.account.get
puts account.dig("data", "account_id"), account.dig("data", "username")
puts account.dig("data", "features", "subscriber_limit")
puts account.dig("data", "sending_paused"), account.dig("data", "sending_paused_since")

client.account.update(
  {
    account: {
      name: "Example Band",
      website_url: "https://example.com",
      social_links: {
        bandcamp: "https://exampleband.bandcamp.com",
        instagram: "https://instagram.com/exampleband",
        spotify: "https://open.spotify.com/artist/example"
      }
    }
  }
)

client.account.update_social_links(
  bandcamp: "https://exampleband.bandcamp.com",
  instagram: "https://instagram.com/exampleband",
  youtube: nil
)

client.account.update_newsletter_settings(
  {
    newsletter_settings: {
      newsletter_name: "Example Band Updates",
      newsletter_description: "News, tour dates, and releases.",
      display_social_links_in_footer: true
    }
  }
)

theme = client.account.create_theme(
  {
    theme: {
      name: "High contrast",
      body_background_colour: "#ffffff",
      body_text_colour: "#111111",
      link_colour: "#005fcc"
    }
  }
)

client.account.update_page_design(
  :subscribe,
  {
    subscribe_page: {
      page_theme_id: theme.dig("data", "id"),
      content: "<p>Join the mailing list.</p>"
    }
  }
)
```

Preview unsaved page designs and confirmation emails before saving them. Each
preview takes the same body as the corresponding update and returns the
rendered HTML in `data.html`.

```ruby
page_preview = client.account.preview_page_design(
  :subscribe,
  { subscribe_page: { content: "<p>Join us.</p>" } }
)
email_preview = client.account.preview_confirmation_email(
  { confirmation_email: { subject: "Please confirm" } }
)
puts page_preview.dig("data", "html"), email_preview.dig("data", "html")
```

Check plan usage, and get the subscribe link and embeddable form.

```ruby
usage = client.account.usage
puts usage.dig("data", "newsletters_this_month"), usage.dig("data", "newsletter_limit")

share = client.account.share
puts share.dig("data", "subscribe_url"), share.dig("data", "embed_code")
```

SendTo settings require the `newsletter_from_email` feature and a read/write
token, because the private address can submit newsletters. Regenerating the
address stops mail to the previous one from creating newsletters.

```ruby
send_to = client.account.send_to_settings
puts send_to.dig("data", "address")

client.account.update_send_to_settings(
  { send_to_settings: { send_to_public: true, send_to_reply_to_enabled: false } }
)
client.account.regenerate_send_to_address
```

### Newsletters

Request bodies are hashes that mirror the BandTools API reference.

```ruby
draft = client.newsletters.create(
  {
    subject: "Spring tour dates",
    message: "<p>Tickets are on sale now.</p>"
  }
)

client.newsletters.send_preview(draft.dig("data", "id"), "you@example.com")
```

Each newsletter has a permanent ID, such as
`NL_7f476d6ca03e42afb91b7e6cca82a04a`. Store the exact `data.id` value the API
returns, including its upper and lower case letters, and don't rely on its
format. It stays the same when the subject changes. Duplicating a newsletter
creates a new ID.

To retry a create safely after a timeout or connection failure, pass an
`idempotency_key:` and reuse the same key and body on every attempt. BandTools
returns the newsletter the first attempt made instead of creating another.
Keys use letters, digits, `_` and `-` (up to 255 characters) and expire after
24 hours. Reusing a key with a different body raises `BandTools::APIError` with
status 422 and a `key_reused` detail.

```ruby
require "securerandom"

idempotency_key = SecureRandom.uuid
newsletter = { subject: "Spring tour dates", message: "<p>Tickets are on sale now.</p>" }

attempts = 0
begin
  attempts += 1
  created = client.newsletters.create(newsletter, idempotency_key:)
rescue BandTools::ConnectionError
  retry if attempts < 3
  raise
end
```

List newsletters by `status` (`draft`, `sent`, `scheduled`, or `held`). Add
`archived: true` for newsletters shown in the public archive, or
`open_review: true` for held newsletters whose review is still open. Sort
drafts by when they were last saved with `updated_desc` or `updated_asc`.

```ruby
recent_drafts = client.newsletters.list(status: "draft", sort: "updated_desc")
archived = client.newsletters.list(status: "sent", archived: true, per_page: 1)
puts archived.dig("meta", "pagination", "total")
in_review = client.newsletters.list(status: "held", open_review: true)
```

Render unsaved content with merge tags filled in, without saving or emailing
it. The response contains `data.subject` and `data.html`.

```ruby
rendered = client.newsletters.render_preview(
  { subject: "Spring tour dates", message: "<p>Tickets are on sale now.</p>" }
)
puts rendered.dig("data", "html")
```

Delete every unscheduled draft at once, except those someone else is editing.
The response gives the number removed in `data.removed` and lists the `id` and
`subject` of each draft kept in `data.locked`. Your own editing lock does not
prevent deletion. This is limited to three requests per credential per hour.

```ruby
removal = client.newsletters.delete_all_drafts
puts removal.dig("data", "removed"), removal.dig("data", "locked")
```

To delete chosen drafts instead, pass up to 500 newsletter IDs. Scheduled and
sent newsletters and drafts someone else is editing are kept, and their IDs are
returned in `data.skipped`. The drafts being edited are also listed in
`data.locked`. IDs that are not yours or no longer exist are in
`data.not_found`. This is limited to 30 requests per credential per hour.

```ruby
drafts = client.newsletters.bulk_delete([draft_id, other_draft_id])
puts drafts.dig("data", "removed"), drafts.dig("data", "skipped")
puts drafts.dig("data", "locked"), drafts.dig("data", "not_found")
```

Deleting a single draft with `newsletters.delete(newsletter_id)` raises `BandTools::APIError`
with status 409 and the code `locked` if someone else is editing it, or
`conflict` if the newsletter has been sent.

Creation also accepts `scheduled_for` when the account has the scheduling
feature. The time must be in the future, on a whole hour, and within 32 days.
Newsletter attachment references in `message` use the opaque ID from
`upload_attachment` or a ready media item. Use neutral
`<attachment id="att_…"></attachment>` references. The API stores and
returns `<h1>` headings as `<h2>`.

Newsletter drafts can be updated, duplicated, scheduled, sent, archived, pinned, and deleted.

```ruby
newsletter_id = draft.dig("data", "id")

client.newsletters.update(
  newsletter_id,
  {
    subject: "Spring tour dates announced",
    message: "<p>New shows have been added.</p>"
  }
)

copy = client.newsletters.duplicate(newsletter_id)
copy_id = copy.dig("data", "id")

client.newsletters.schedule(newsletter_id, "2026-06-01T10:00:00Z")
client.newsletters.cancel_schedule(newsletter_id)

client.newsletters.send(newsletter_id)
```

Sending submits a newsletter for assessment. Check `moderation_status` and
`held_reason` on the newsletter. Preflight failures expose a code such as
`sending_paused` or `plan_limit_reached`. Once the newsletter has been sent,
you can change its archive placement.

Appeal a rejected newsletter, or withdraw one awaiting review back to drafts.
Both return the updated newsletter, or raise a 409 `conflict` when the action
is not available.

```ruby
client.newsletters.appeal(newsletter_id)
client.newsletters.withdraw(newsletter_id)
```

List the recipients of a sent newsletter. Filter by delivery status with
`filter` and search by email address with `q`. `meta.counts` gives the number
of deliveries with each status before filtering.

```ruby
recipients = client.newsletters.deliveries(
  newsletter_id, filter: "permanent_fail", q: "example.com"
)
puts recipients.dig("meta", "counts")
```

```ruby
client.newsletters.add_to_archive(newsletter_id)
client.newsletters.pin(newsletter_id)
client.newsletters.unpin(newsletter_id)
client.newsletters.remove_from_archive(newsletter_id)

client.newsletters.delete(copy_id)
```

When updating a shared draft as a collaborator, first load the newsletter and
include its current `lock_version`. Owners may omit this field.

```ruby
latest = client.newsletters.get(newsletter_id)
client.newsletters.update(
  newsletter_id,
  {
    message: "<p>Updated by a collaborator.</p>",
    lock_version: latest.dig("data", "lock_version")
  }
)
```

An approved, previously sent newsletter can also be sent to subscribers who
joined after the original send.

```ruby
result = client.newsletters.send_to_new_subscribers(newsletter_id)
puts result.dig("data", "new_subscribers_count")
```

Each newsletter in `newsletters.list` and `shared_newsletters.list` includes a
`lock` with the current editor and when their lock expires, or null if nobody is
editing. Taking or releasing a lock does not change `lock_version`, so list the
newsletters again to see the latest locks. Lists leave out `message` and `html`;
get a single newsletter to read them.

Collaborator and lock helpers are available for shared editing workflows.
Invitations can return `sending_paused` (422) during a pause or suspension.

```ruby
invitation = client.newsletters.invite_collaborator(newsletter_id, "collaborator@example.com")
client.newsletters.resend_collaborator_invitation(newsletter_id, invitation.dig("data", "id"))
collaborators = client.newsletters.collaborators(newsletter_id)

lock = client.newsletters.acquire_lock(newsletter_id)
client.newsletters.refresh_lock(newsletter_id)
client.newsletters.release_lock(newsletter_id)
```

### Uploads

Uploads accept filesystem paths.

Newsletter attachments can be PDF, JPEG, PNG, GIF, WebP, MP3, MP4, or MPEG
video files up to 20 MiB. The content type is inferred from the filename; pass
`content_type:` when the filename does not identify it or when uploading MP4
audio. Uploads allow up to 120 seconds by default; customise this with the
client's `upload_timeout:` keyword when needed.

```ruby
attachment = client.newsletters.upload_attachment("poster.jpg")
audio = client.newsletters.upload_attachment("track.bin", content_type: "audio/mp4")
puts attachment

client.account.upload_picture("profile.png")
client.account.upload_page_background_image(:subscribe, "background.jpg")
```

### Media Library

The media library is available on every plan. Media uploads and newsletter
attachments share the plan’s storage allowance. Media files use the same
allowlist and 20 MiB limit as newsletter attachments. Use `client.media_library.storage`
for the account’s usage and allowance.

Upload a new file, or enrol an owned `att_…` attachment without sending the
file again. In batch mode, a 202 response means completion is queued. Poll the
media item by its `med_…` ID until its state is `ready` or `failed`. The upload
and enrolment results include the HTTP status, the `Location` header, and the
JSON body. If a 503 includes `Location`, wait for `Retry-After` and poll the
item at that location before resubmitting the file. Repeating JSON enrolment
with the same attachment ID reuses its reservation.

A ready item’s `attachment_id` can be used in a newsletter’s
`<attachment id="att_…"></attachment>` reference. The download and preview
helpers return the original’s storage URL. Fetch it separately without the BandTools bearer
token. Private storage URLs expire after five minutes.

Use the current `lock_version` when replacing tags. An empty tag array clears
them. List filters match all selected tags. The response includes unknown tags
in `meta.pagination.unknown_tags`. Removing an item retains the file and allows
it to be restored. Permanent deletion requires an eligible removed item. Poll
the returned `mpr_…` operation until it completes.

```ruby
media = client.media_library
upload = media.upload("poster.jpg", tags: ["tour"], mode: "batch")
puts upload.status_code, upload.location
item_id = upload.body.dig("data", "id")

enrolled = media.enrol("att_123", tags: ["press"])
page = media.list(type: "image", tags: ["tour"], per_page: 10)
untagged = media.list(untagged: true)
tags = media.list_tags
```

Before uploading, check whether files are already in the library. Send 1–40
files with a Base64 MD5 checksum, byte size, and content type. `data.matches`
has one entry per file, in order, which is `nil` when there is no match. Read
tokens can use this lookup.

```ruby
require "digest"

data = File.binread("poster.jpg")
duplicates = media.find_duplicates(
  [{ checksum: Digest::MD5.base64digest(data), byte_size: data.bytesize, content_type: "image/jpeg" }]
)
puts duplicates.dig("data", "matches", 0)
```

Once the item is ready, use its current lock version to update it.

```ruby
item = media.get(item_id)
media.update_tags(item_id, tags: ["tour", "press"], lock_version: item.dig("data", "lock_version"))
url = media.download_url(item_id)

# A WebP thumbnail (or video poster) as bytes, when `thumbnail_url` is set.
thumbnail = media.thumbnail(item_id)
# The storage URL for viewing the original inline, when `preview_url` is set.
preview_url = media.preview_url(item_id)

media.remove(item_id)
media.restore(item_id)
```

To permanently delete an eligible removed item, request a purge and poll its
operation.

```ruby
media.remove(item_id)
deletion = media.purge(item_id)
operation = media.get_deletion(deletion.body.dig("data", "id"))
```

### Automatic Newsletters

Automatic newsletters can be created from feed URLs, paused, resumed, and validated.

```ruby
validation = client.automatic_newsletters.validate_feed("https://example.com/feed.xml")
puts validation

automatic = client.automatic_newsletters.create(
  {
    automatic_newsletter: {
      name: "Blog updates",
      feed_url: "https://example.com/feed.xml",
      behaviour: "draft",
      frequency: "daily"
    }
  }
)

automatic_id = automatic.dig("data", "id")
client.automatic_newsletters.pause(automatic_id)
client.automatic_newsletters.resume(automatic_id)
```

### Webhooks

Use webhooks to receive BandTools events in your own application.
`newsletter.sent` fires on approval for an initial send. Poll the newsletter
for its moderation status.

```ruby
webhook = client.webhooks.create(
  {
    webhook: {
      name: "Production sync",
      url: "https://example.com/bandtools/webhooks",
      event_types: ["subscriber.created", "newsletter.sent"]
    }
  }
)

webhook_id = webhook.dig("data", "id")
client.webhooks.rotate_signing_secret(webhook_id)
client.webhooks.update(webhook_id, { webhook: { enabled: true } })
client.webhooks.delete(webhook_id)
```

### Error Handling

API errors expose the machine-readable `code` and any recovery headers.
Use `location` to resume media operations. `retry_after` is the number of
seconds to wait before trying again, such as after a 429. For `rate_limited`
errors this is the shortest time to wait. Most limits last an hour, so wait
longer after each further 429.

Stop using a token as soon as it returns a 401. After 600 failed
authentications in an hour, BandTools refuses requests from your IP address with
a 429 for up to an hour, even those with a valid token.

API errors and connection failures are exposed as BandTools-specific exceptions.

```ruby
begin
  client.subscribers.add("not-an-email")
rescue BandTools::APIError => e
  warn "#{e.status_code} #{e.code}: #{e.message}"
  warn e.response.inspect
rescue BandTools::ConnectionError => e
  warn "Could not reach BandTools: #{e.message}"
end
```

## Development

```bash
bundle exec rake test
bundle exec rubocop
```

The tests use a fake HTTP transport and do not call the live BandTools API.
GitHub Actions runs RuboCop and the unit tests on Ruby 3.4.

## Copyright

Copyright (c) 2026 BandTools Ltd.

This project is licensed under the MIT licence. See [LICENSE](LICENSE).
