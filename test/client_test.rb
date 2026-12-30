# frozen_string_literal: true

require 'test_helper'

class FakeHTTPResponse
  attr_reader :body, :code, :message

  def initialize(code: '200', body: '{"data":{"id":"acct_123"}}', headers: {})
    @code = code
    @body = body
    @message = 'OK'
    @headers = { 'Content-Type' => 'application/json' }.merge(headers)
  end

  def [](key)
    @headers[key]
  end
end

class FakeHTTPSuccess < FakeHTTPResponse; end

class FakeHTTPNoContent < FakeHTTPSuccess
  def initialize
    super(code: '204', body: '')
  end
end

class FakeHTTPError < FakeHTTPResponse; end

class FakeHTTP
  class << self
    attr_accessor :last_open_timeout, :last_read_timeout, :response, :requests, :uris

    def start(hostname, port, use_ssl:)
      http = new(hostname, port, use_ssl)
      yield http
    end
  end

  attr_accessor :read_timeout, :open_timeout

  def initialize(hostname, port, use_ssl)
    @hostname = hostname
    @port = port
    @use_ssl = use_ssl
  end

  def request(request)
    self.class.last_open_timeout = open_timeout
    self.class.last_read_timeout = read_timeout
    self.class.requests << request
    self.class.uris << [@hostname, @port, @use_ssl]

    response = self.class.response
    raise response if response.is_a?(Exception)

    response
  end
end

class BandToolsClientTest < Minitest::Test
  def setup
    FakeHTTP.response = FakeHTTPSuccess.new
    FakeHTTP.requests = []
    FakeHTTP.uris = []
    FakeHTTP.last_open_timeout = nil
    FakeHTTP.last_read_timeout = nil
  end

  def client(response = nil)
    FakeHTTP.response = response if response
    client = BandTools::Client.new(
      api_token: 'test-token',
      base_url: 'https://example.test/api/v1',
      timeout: 12.5
    )
    client.transport.http_client = FakeHTTP
    client
  end

  def last_request
    FakeHTTP.requests.last
  end

  def test_media_list_preserves_properties_and_sends_repeated_tags
    body = {
      'data' => [{ 'id' => 'med_1', 'frame_rate' => 29.97 }],
      'meta' => { 'pagination' => { 'unknown_tags' => ['press & radio'] } }
    }
    media = client(FakeHTTPSuccess.new(body: JSON.generate(body))).media_library

    assert_equal(body, media.list(page: 2, per_page: 5, status: 'removed', type: 'video',
                                  sort: 'size_desc', tags: ['live', 'press & radio']))
    uri = URI(last_request.path)

    assert_equal('/api/v1/media-library', uri.path)
    assert_equal([['page', '2'], ['per_page', '5'], ['status', 'removed'], ['type', 'video'],
                  ['sort', 'size_desc'], ['tags[]', 'live'], ['tags[]', 'press & radio']],
                 URI.decode_www_form(uri.query))
  end

  def test_media_multipart_upload_returns_status_and_location
    location = 'https://example.test/api/v1/media-library/med_1'
    body = { 'data' => { 'id' => 'med_1', 'state' => 'processing' } }
    media = client(FakeHTTPSuccess.new(code: '202', body: JSON.generate(body),
                                       headers: { 'Location' => location })).media_library
    Dir.mktmpdir do |directory|
      path = File.join(directory, 'track.bin')
      File.binwrite(path, "\xff".b)
      result = media.upload(path, tags: %w[live café], mode: 'batch', content_type: 'audio/mp4')

      assert_equal([202, location, body], [result.status_code, result.location, result.body])
    end

    assert_instance_of(Net::HTTP::Post, last_request)
    assert_equal('/api/v1/media-library', last_request.path)
    assert_equal(120, FakeHTTP.last_read_timeout)
    assert_includes(last_request.body, 'name="file"; filename="track.bin"')
    assert_includes(last_request.body, "Content-Type: audio/mp4\r\n\r\n\xff".b)
    assert_includes(last_request.body, "name=\"tags[]\"\r\n\r\nlive")
    assert_includes(last_request.body, "name=\"tags[]\"\r\n\r\ncafé".b)
    assert_includes(last_request.body, "name=\"mode\"\r\n\r\nbatch")
  end

  def test_media_enrolment_sends_json_using_upload_timeout
    location = 'https://example.test/api/v1/media-library/med_1'
    body = { 'data' => { 'id' => 'med_1', 'state' => 'ready' } }
    media = client(FakeHTTPSuccess.new(body: JSON.generate(body),
                                       headers: { 'Location' => location })).media_library

    result = media.enrol('att_1', tags: ['press'])

    assert_equal([200, location, body], [result.status_code, result.location, result.body])
    assert_instance_of(Net::HTTP::Post, last_request)
    assert_equal('/api/v1/media-library', last_request.path)
    assert_equal(120, FakeHTTP.last_read_timeout)
    assert_equal({ 'attachment_id' => 'att_1', 'tags' => ['press'], 'mode' => 'inline' },
                 JSON.parse(last_request.body))
  end

  def test_media_item_and_deletion_methods_use_the_documented_routes
    location = 'https://example.test/api/v1/media-library/deletions/mpr_1'
    body = { 'data' => { 'id' => 'mpr_1', 'state' => 'queued' } }
    media = client(FakeHTTPSuccess.new(code: '202', body: JSON.generate(body),
                                       headers: { 'Location' => location })).media_library
    media.get('med_1')
    media.update_tags('med_1', tags: [], lock_version: 0)
    media.restore('med_1')
    deletion = media.purge('med_1')
    media.get_deletion('mpr_1')
    media.list_tags
    media.storage

    assert_equal([202, location, body], [deletion.status_code, deletion.location, deletion.body])
    assert_equal([['GET', '/api/v1/media-library/med_1'], ['PATCH', '/api/v1/media-library/med_1'],
                  ['POST', '/api/v1/media-library/med_1/restore'],
                  ['POST', '/api/v1/media-library/med_1/purge'],
                  ['GET', '/api/v1/media-library/deletions/mpr_1'],
                  ['GET', '/api/v1/media-library/tags'], ['GET', '/api/v1/media-library/storage']],
                 FakeHTTP.requests.map { |request| [request.method, request.path] })
    assert_equal({ 'tags' => [], 'lock_version' => 0 }, JSON.parse(FakeHTTP.requests[1].body))
  end

  def test_media_remove_accepts_empty_response
    assert_nil(client(FakeHTTPNoContent.new).media_library.remove('med_1'))
    assert_instance_of(Net::HTTP::Delete, last_request)
    assert_equal('/api/v1/media-library/med_1', last_request.path)
  end

  def test_media_download_returns_storage_url_without_following_redirect
    location = 'https://storage.example.test/signed'
    media = client(FakeHTTPResponse.new(code: '302', body: '',
                                        headers: { 'Location' => location })).media_library

    assert_equal(location, media.download_url('med_1'))
    assert_equal(1, FakeHTTP.requests.size)
    assert_instance_of(Net::HTTP::Get, last_request)
    assert_equal('/api/v1/media-library/med_1/download', last_request.path)
    assert_equal('Bearer test-token', last_request['Authorization'])
  end

  def test_api_errors_preserve_codes_and_media_recovery_headers
    location = 'https://example.test/api/v1/media-library/med_1'
    body = '{"error":{"code":"storage_unavailable","message":"Retry later"}}'
    media = client(FakeHTTPError.new(code: '503', body:,
                                     headers: { 'Location' => location,
                                                'Retry-After' => '5' })).media_library

    error = assert_raises(BandTools::APIError) { media.enrol('att_1') }

    assert_equal(503, error.status_code)
    assert_equal('storage_unavailable', error.code)
    assert_equal(location, error.location)
    assert_equal('5', error.retry_after)
  end

  def test_default_base_url_uses_production_api
    client = BandTools::Client.new(api_token: 'test-token')
    client.transport.http_client = FakeHTTP

    client.account.get

    assert_equal(['bandtools.app', 443, true], FakeHTTP.uris.last)
    assert_equal('/api/v1/account', last_request.path)
  end

  def test_get_request_adds_auth_headers_and_query_params
    result = client.subscribers.list(page: 2, per_page: 50, sort: 'email_desc')

    assert_equal({ 'data' => { 'id' => 'acct_123' } }, result)
    assert_instance_of(Net::HTTP::Get, last_request)
    assert_equal('/api/v1/subscribers?page=2&per_page=50&sort=email_desc', last_request.path)
    assert_equal('Bearer test-token', last_request['Authorization'])
    assert_equal('application/json', last_request['Accept'])
  end

  def test_account_response_includes_plan_features
    response = FakeHTTPSuccess.new(
      body: JSON.generate(
        data: {
          id: 'acct_123',
          social_links: {
            bandcamp: 'https://testuser.bandcamp.com',
            instagram: 'https://instagram.com/testuser'
          },
          features: {
            automatic_newsletters: true,
            duplicate_newsletter: true,
            subscriber_limit: 1000,
            unlimited_newsletters: true
          }
        }
      )
    )

    result = client(response).account.get

    assert(result.dig('data', 'features', 'automatic_newsletters'))
    assert_equal(1000, result.dig('data', 'features', 'subscriber_limit'))
    assert_equal('https://testuser.bandcamp.com', result.dig('data', 'social_links', 'bandcamp'))
    assert_equal('/api/v1/account', last_request.path)
  end

  def test_permanent_account_id_is_returned_separately_from_username
    account_id = 'acct_3f9c1b7e2a5d4c8096e1f0a7b2d43c58'
    body = JSON.generate({ data: { id: 'newname', account_id:, username: 'newname' } })

    data = client(FakeHTTPSuccess.new(body:)).account.get['data']

    assert_equal(account_id, data['account_id'])
    assert_equal(data['username'], data['id'])
  end

  def test_json_request_encodes_body
    response = FakeHTTPSuccess.new(code: '201', body: '{"data":{"id":"sub_123"}}')
    result = client(response).subscribers.add('fan@example.com')

    assert_equal({ 'data' => { 'id' => 'sub_123' } }, result)
    assert_instance_of(Net::HTTP::Post, last_request)
    assert_equal('application/json', last_request['Content-Type'])
    assert_equal({ 'email_address' => 'fan@example.com' }, JSON.parse(last_request.body))
  end

  def test_delete_returns_nil_for_no_content
    result = client(FakeHTTPNoContent.new).subscribers.delete('sub_123')

    assert_nil(result)
    assert_instance_of(Net::HTTP::Delete, last_request)
  end

  def test_binary_response_is_returned_as_bytes
    image = "\x89PNG\r\n".b
    response = FakeHTTPSuccess.new(body: image, headers: { 'Content-Type' => 'image/png' })

    assert_equal(image, client(response).account.download_picture)
  end

  def test_multipart_upload_sets_content_type_and_body
    response = FakeHTTPSuccess.new(code: '201', body: '{"data":{"id":"att_123"}}')
    Tempfile.create(['cover', '.jpg']) do |file|
      file.binmode
      file.write('image-bytes')
      file.close

      result = client(response).newsletters.upload_attachment(file.path)

      assert_equal({ 'data' => { 'id' => 'att_123' } }, result)
      assert_instance_of(Net::HTTP::Post, last_request)
      assert_includes(last_request['Content-Type'], 'multipart/form-data; boundary=')
      assert_includes(last_request.body, 'name="file"; filename="cover')
      assert_includes(last_request.body, 'Content-Type: image/jpeg')
      assert_includes(last_request.body, 'image-bytes')
      assert_equal(120, FakeHTTP.last_read_timeout)
    end
  end

  def test_attachment_uploads_use_api_supported_content_types
    response = FakeHTTPSuccess.new(code: '201', body: '{"data":{"id":"att_123"}}')
    content_types = {
      '.pdf' => 'application/pdf',
      '.m4a' => 'audio/mp4',
      '.mp3' => 'audio/mpeg',
      '.mp4' => 'video/mp4',
      '.mpeg' => 'video/mpeg'
    }

    content_types.each do |extension, content_type|
      Tempfile.create(['attachment', extension]) do |file|
        file.binmode
        file.write('attachment-bytes')
        file.close

        client(response).newsletters.upload_attachment(file.path)

        assert_includes(last_request.body, "Content-Type: #{content_type}")
      end
    end
  end

  def test_attachment_upload_allows_an_explicit_content_type_override
    response = FakeHTTPSuccess.new(code: '201', body: '{"data":{"id":"att_123"}}')
    Tempfile.create(['track', '.bin']) do |file|
      file.binmode
      file.write('audio-bytes')
      file.close

      client(response).newsletters.upload_attachment(file.path, content_type: 'audio/mp4')

      assert_includes(last_request.body, 'Content-Type: audio/mp4')
    end
  end

  def test_newsletter_updates_pass_collaborator_lock_versions
    client.newsletters.update('nws_123', { subject: 'Updated subject', lock_version: 7 })

    assert_instance_of(Net::HTTP::Patch, last_request)
    assert_equal('/api/v1/newsletters/nws_123', last_request.path)
    assert_equal(
      { 'subject' => 'Updated subject', 'lock_version' => 7 },
      JSON.parse(last_request.body)
    )
  end

  def test_newsletter_archive_and_duplicate_operations_use_schema_paths
    client.newsletters.add_to_archive('nws_123')
    client.newsletters.remove_from_archive('nws_123')
    client.newsletters.duplicate('nws_123')

    requests = FakeHTTP.requests.last(3)

    assert_instance_of(Net::HTTP::Post, requests[0])
    assert_equal('/api/v1/newsletters/nws_123/archive', requests[0].path)
    assert_instance_of(Net::HTTP::Delete, requests[1])
    assert_equal('/api/v1/newsletters/nws_123/archive', requests[1].path)
    assert_instance_of(Net::HTTP::Post, requests[2])
    assert_equal('/api/v1/newsletters/nws_123/duplicate', requests[2].path)
  end

  def test_newsletter_send_to_new_subscribers_uses_schema_path
    response = FakeHTTPSuccess.new(code: '202', body: '{"data":{"status":"queued"}}')
    result = client(response).newsletters.send_to_new_subscribers('nws_123')

    assert_equal({ 'data' => { 'status' => 'queued' } }, result)
    assert_instance_of(Net::HTTP::Post, last_request)
    assert_equal('/api/v1/newsletters/nws_123/send-to-new-subscribers', last_request.path)
  end

  def test_newsletter_schedule_uses_scheduled_for_request_field
    client.newsletters.schedule('nws_123', '2026-06-01T10:00:00Z')

    assert_instance_of(Net::HTTP::Post, last_request)
    assert_equal('/api/v1/newsletters/nws_123/schedule', last_request.path)
    assert_equal({ 'scheduled_for' => '2026-06-01T10:00:00Z' }, JSON.parse(last_request.body))
  end

  def test_update_social_links_uses_account_request_field
    client.account.update_social_links(
      bandcamp: 'https://testuser.bandcamp.com',
      instagram: 'https://instagram.com/testuser',
      youtube: nil
    )

    assert_instance_of(Net::HTTP::Patch, last_request)
    assert_equal('/api/v1/account', last_request.path)
    assert_equal(
      {
        'account' => {
          'social_links' => {
            'bandcamp' => 'https://testuser.bandcamp.com',
            'instagram' => 'https://instagram.com/testuser',
            'youtube' => nil
          }
        }
      },
      JSON.parse(last_request.body)
    )
  end

  def test_update_social_links_rejects_unrecognised_platforms_before_request
    assert_raises(ArgumentError) do
      client.account.update_social_links(myspace: 'https://example.com/testuser')
    end

    assert_empty(FakeHTTP.requests)
  end

  def calls
    FakeHTTP.requests.map { |request| [request.method, request.path] }
  end

  def test_subscriber_search_deliveries_and_activity_use_query_params
    subscribers = client.subscribers
    subscribers.list(per_page: 10, q: 'fan@')
    subscribers.deliveries('sub_1', page: 2, per_page: 5, sort: 'sent_asc')
    subscribers.activity(page: 3, action: 'Unsubscribed')

    assert_equal([['GET', '/api/v1/subscribers?per_page=10&q=fan%40'],
                  ['GET', '/api/v1/subscribers/sub_1/deliveries?page=2&per_page=5&sort=sent_asc'],
                  ['GET', '/api/v1/subscribers/activity?page=3&action=Unsubscribed']], calls)
  end

  def test_subscriber_export_returns_json_rows_or_csv_text
    rows = [{ 'email_address' => 'fan@example.com', 'subscribe_date' => '2026-12-01T10:00:00Z' }]

    assert_equal(rows, client(FakeHTTPSuccess.new(body: JSON.generate(rows))).subscribers.export)

    csv = "email_address,subscribe_date\nfan@example.com,2026-12-01\n"
    response = FakeHTTPSuccess.new(body: csv, headers: { 'Content-Type' => 'text/csv' })

    assert_equal(csv, client(response).subscribers.export(format: 'csv'))
    assert_equal([['GET', '/api/v1/subscribers/export?format=json'],
                  ['GET', '/api/v1/subscribers/export?format=csv']], calls)
  end

  def test_subscriber_export_rate_limit_raises_api_error_with_retry_after
    body = '{"error":{"code":"rate_limited","message":"Too many exports"}}'
    response = FakeHTTPError.new(code: '429', body:, headers: { 'Retry-After' => '3600' })

    error = assert_raises(BandTools::APIError) { client(response).subscribers.export }

    assert_equal(429, error.status_code)
    assert_equal('3600', error.retry_after)
  end

  def test_add_subscriber_at_confirmation_limit_raises_api_error_with_retry_after
    body = '{"error":{"code":"confirmation_limit_reached",' \
           '"message":"Confirmation email limit reached for this address.","details":[]}}'
    response = FakeHTTPError.new(code: '429', body:, headers: { 'Retry-After' => '3600' })

    error = assert_raises(BandTools::APIError) do
      client(response).subscribers.add('fan@example.com')
    end

    assert_equal(429, error.status_code)
    assert_equal('confirmation_limit_reached', error.code)
    assert_equal('3600', error.retry_after)
  end

  def test_account_usage_sharing_send_to_and_previews_use_documented_routes
    account = client(FakeHTTPSuccess.new(body: '{"data":{"html":"<p>Preview</p>"}}')).account
    account.usage
    account.share
    account.send_to_settings
    account.update_send_to_settings({ send_to_settings: { send_to_public: true } })
    account.regenerate_send_to_address
    preview = account.preview_page_design(:archive, { archive_page: { content: '<p>Hi</p>' } })
    account.preview_confirmation_email({ confirmation_email: { subject: 'Confirm' } })

    assert_equal({ 'data' => { 'html' => '<p>Preview</p>' } }, preview)
    assert_equal([%w[GET /api/v1/account/usage], %w[GET /api/v1/account/share],
                  %w[GET /api/v1/account/send-to-settings],
                  %w[PATCH /api/v1/account/send-to-settings],
                  %w[POST /api/v1/account/send-to-settings/regenerate],
                  %w[POST /api/v1/account/archive-page/preview],
                  %w[POST /api/v1/account/confirmation-email/preview]], calls)
    assert_equal({ 'send_to_settings' => { 'send_to_public' => true } },
                 JSON.parse(FakeHTTP.requests[3].body))
    assert_equal({ 'archive_page' => { 'content' => '<p>Hi</p>' } },
                 JSON.parse(FakeHTTP.requests[5].body))
    assert_equal({ 'confirmation_email' => { 'subject' => 'Confirm' } },
                 JSON.parse(FakeHTTP.requests[6].body))
    assert_raises(ArgumentError) { account.preview_page_design(:landing, {}) }
  end

  def test_newsletter_filters_review_actions_deliveries_and_previews
    newsletters = client(FakeHTTPSuccess.new(body: '{"data":{"removed":2}}')).newsletters
    newsletters.list(status: 'sent', per_page: 1, archived: true)
    newsletters.list(status: 'held', open_review: true)
    newsletters.list(status: 'draft', sort: 'updated_desc')
    newsletters.delete_all_drafts
    newsletters.render_preview({ subject: 'Hello', message: '<p>Hi</p>' })
    newsletters.appeal('nws_1')
    newsletters.withdraw('nws_1')
    newsletters.deliveries('nws_1', page: 2, filter: 'permanent_fail', q: 'example')
    newsletters.resend_collaborator_invitation('nws_1', 7)

    assert_equal([['GET', '/api/v1/newsletters?per_page=1&status=sent&archived=true'],
                  ['GET', '/api/v1/newsletters?status=held&open_review=true'],
                  ['GET', '/api/v1/newsletters?status=draft&sort=updated_desc'],
                  ['DELETE', '/api/v1/newsletters?status=draft&confirm=true'],
                  ['POST', '/api/v1/newsletters/rendered-preview'],
                  ['POST', '/api/v1/newsletters/nws_1/appeal'],
                  ['POST', '/api/v1/newsletters/nws_1/withdraw'],
                  ['GET',
                   '/api/v1/newsletters/nws_1/deliveries?page=2&filter=permanent_fail&q=example'],
                  ['POST', '/api/v1/newsletters/nws_1/collaborators/7/resend']], calls)
    assert_equal({ 'subject' => 'Hello', 'message' => '<p>Hi</p>' },
                 JSON.parse(FakeHTTP.requests[4].body))
  end

  def test_newsletter_appeal_conflict_raises_api_error
    body = '{"error":{"code":"conflict","message":"The appeal window has closed"}}'

    error = assert_raises(BandTools::APIError) do
      client(FakeHTTPError.new(code: '409', body:)).newsletters.appeal('nws_1')
    end

    assert_equal(409, error.status_code)
    assert_equal('The appeal window has closed', error.message)
  end

  def test_media_untagged_filter_and_duplicate_lookup
    body = { 'data' => { 'matches' => [{ 'id' => 'med_1', 'filename' => 'a.png',
                                         'removed' => false }, nil] } }
    media = client(FakeHTTPSuccess.new(body: JSON.generate(body))).media_library
    files = [{ checksum: 'rL0Y20zC+Fzt72VPzMSk2A==', byte_size: 3, content_type: 'image/png' },
             { checksum: 'CY9rzUYh03PK3k6DJie09g==', byte_size: 4, content_type: 'audio/mpeg' }]

    media.list(untagged: true)

    assert_equal(body, media.find_duplicates(files))
    assert_equal([['GET', '/api/v1/media-library?untagged=1'],
                  ['POST', '/api/v1/media-library/duplicates']], calls)
    assert_equal({ 'files' => files.map { |file| file.transform_keys(&:to_s) } },
                 JSON.parse(FakeHTTP.requests[1].body))
  end

  def test_media_thumbnail_returns_bytes
    response = FakeHTTPSuccess.new(body: 'RIFF', headers: { 'Content-Type' => 'image/webp' })

    assert_equal('RIFF', client(response).media_library.thumbnail('med_1'))
    assert_equal([['GET', '/api/v1/media-library/med_1/thumbnail']], calls)
  end

  def test_media_preview_returns_storage_url_without_following_redirect
    location = 'https://storage.example.test/preview'
    media = client(FakeHTTPResponse.new(code: '302', body: '',
                                        headers: { 'Location' => location })).media_library

    assert_equal(location, media.preview_url('med_1'))
    assert_equal([['GET', '/api/v1/media-library/med_1/preview']], calls)
  end

  def test_bulk_deletion_posts_chosen_subscriber_and_draft_ids
    body = { 'data' => { 'removed' => 1, 'skipped' => ['nws_sent'], 'not_found' => ['nws_gone'] } }
    api = client(FakeHTTPSuccess.new(body: JSON.generate(body)))
    api.subscribers.bulk_delete(%w[hash_1 hash_2])

    assert_equal(body, api.newsletters.bulk_delete(%w[nws_1 nws_sent nws_gone]))
    assert_equal([%w[POST /api/v1/subscribers/bulk-delete],
                  %w[POST /api/v1/newsletters/bulk-delete]], calls)
    assert_equal({ 'ids' => %w[hash_1 hash_2] }, JSON.parse(FakeHTTP.requests[0].body))
    assert_equal({ 'ids' => %w[nws_1 nws_sent nws_gone] }, JSON.parse(FakeHTTP.requests[1].body))
  end

  def test_draft_deletion_returns_drafts_someone_else_is_editing
    locked = [{ 'id' => 'nws_locked', 'subject' => 'Tour diary' }]
    all_body = { 'data' => { 'removed' => 2, 'locked' => locked } }
    chosen_body = { 'data' => { 'removed' => 1, 'skipped' => ['nws_locked'],
                                'locked' => locked, 'not_found' => [] } }

    api = client(FakeHTTPSuccess.new(body: JSON.generate(all_body)))

    assert_equal(all_body, api.newsletters.delete_all_drafts)

    api = client(FakeHTTPSuccess.new(body: JSON.generate(chosen_body)))

    assert_equal(chosen_body, api.newsletters.bulk_delete(%w[nws_1 nws_locked]))
  end

  def test_deleting_draft_someone_else_is_editing_raises_api_error
    body = '{"error":{"code":"locked","message":"Someone else is editing this draft."}}'

    error = assert_raises(BandTools::APIError) do
      client(FakeHTTPError.new(code: '409', body:)).newsletters.delete('nws_locked')
    end

    assert_equal(409, error.status_code)
    assert_equal('locked', error.code)
    assert_equal([%w[DELETE /api/v1/newsletters/nws_locked]], calls)
  end

  def test_completed_import_reports_rows_left_out_at_subscriber_limit
    body = { 'data' => { 'id' => 'imp_1', 'status' => 'completed',
                         'skipped_count' => 1, 'left_out_rows_count' => 12 } }

    assert_equal(body, client(FakeHTTPSuccess.new(body: JSON.generate(body)))
      .subscribers.import('imp_1'))
  end

  def test_bulk_deletion_validation_error_raises_api_error
    body = '{"error":{"code":"validation_failed","message":"Provide between 1 and 500 ids"}}'

    error = assert_raises(BandTools::APIError) do
      client(FakeHTTPError.new(code: '422', body:)).subscribers.bulk_delete([])
    end

    assert_equal(422, error.status_code)
    assert_equal('Provide between 1 and 500 ids', error.message)
  end

  def test_newsletter_create_sends_idempotency_key_only_when_given
    body = { 'data' => { 'id' => 'nws_1', 'subject' => 'Spring tour dates' } }
    api = client(FakeHTTPSuccess.new(code: '201', body: JSON.generate(body)))
    api.newsletters.create({ subject: 'Spring tour dates' })

    assert_equal(body, api.newsletters.create({ subject: 'Spring tour dates' },
                                              idempotency_key: 'tour-2027-spring'))
    assert_equal([%w[POST /api/v1/newsletters], %w[POST /api/v1/newsletters]], calls)
    assert_nil(FakeHTTP.requests[0]['Idempotency-Key'])
    assert_equal('tour-2027-spring', FakeHTTP.requests[1]['Idempotency-Key'])
    assert_equal('Bearer test-token', FakeHTTP.requests[1]['Authorization'])
    assert_equal({ 'subject' => 'Spring tour dates' }, JSON.parse(FakeHTTP.requests[1].body))
  end

  def test_replayed_newsletter_create_returns_existing_newsletter
    body = { 'data' => { 'id' => 'nws_1', 'subject' => 'Spring tour dates' } }
    headers = { 'Content-Type' => 'application/json', 'Idempotent-Replayed' => 'true' }
    api = client(FakeHTTPSuccess.new(body: JSON.generate(body), headers:))

    assert_equal(body, api.newsletters.create({ subject: 'Spring tour dates' },
                                              idempotency_key: 'tour-2027-spring'))
  end

  def test_reused_idempotency_key_raises_api_error
    error_body = {
      'error' => {
        'code' => 'validation_failed',
        'message' => 'Idempotency-Key was already used with a different request',
        'details' => [{ 'field' => 'Idempotency-Key', 'code' => 'key_reused' }]
      }
    }
    error = FakeHTTPError.new(code: '422', body: JSON.generate(error_body),
                              headers: { 'Content-Type' => 'application/json' })

    exception = assert_raises(BandTools::APIError) do
      client(error).newsletters.create({ subject: 'Different' },
                                       idempotency_key: 'tour-2027-spring')
    end

    assert_equal(422, exception.status_code)
    assert_equal('validation_failed', exception.code)
    assert_equal(error_body, exception.response)
  end

  def test_permanent_newsletter_ids_are_sent_exactly_as_returned
    id = 'NL_7f476d6ca03e42afb91b7e6cca82a04a'
    body = JSON.generate({ data: { id:, subject: 'Renamed', lock: nil } })
    newsletters = client(FakeHTTPSuccess.new(body:)).newsletters

    renamed = newsletters.update(id, { subject: 'Renamed' })
    newsletters.get(renamed.dig('data', 'id'))
    newsletters.collaborators(id)
    newsletters.refresh_lock(id)
    newsletters.bulk_delete([id])

    path = "/api/v1/newsletters/#{id}"

    assert_equal([['PATCH', path], ['GET', path], ['GET', "#{path}/collaborators"],
                  ['PATCH', "#{path}/lock/heartbeat"],
                  ['POST', '/api/v1/newsletters/bulk-delete']], calls)
    assert_equal({ 'ids' => [id] }, JSON.parse(FakeHTTP.requests[4].body))
  end

  def test_api_error_uses_error_message_from_json_response
    body = JSON.generate({ error: { message: 'Email address is invalid' } })
    error = FakeHTTPError.new(code: '422', body:, headers: { 'Content-Type' => 'application/json' })

    exception = assert_raises(BandTools::APIError) do
      client(error).subscribers.add('not-an-email')
    end

    assert_equal(422, exception.status_code)
    assert_equal('Email address is invalid', exception.message)
    assert_equal({ 'error' => { 'message' => 'Email address is invalid' } }, exception.response)
  end

  def test_connection_errors_are_wrapped
    assert_raises(BandTools::ConnectionError) do
      client(SocketError.new('network down')).account.get
    end
  end

  def test_invalid_page_design_slug_is_rejected_before_request
    assert_raises(ArgumentError) do
      client.account.page_design(:landing)
    end

    assert_empty(FakeHTTP.requests)
  end
end
