# frozen_string_literal: true

require_relative '../transport'

module BandTools
  module Resources
    class Newsletters
      def initialize(transport)
        @transport = transport
      end

      def list(page: nil, per_page: nil, status: nil, sort: nil, archived: false,
               open_review: false)
        query = {
          page:, per_page:, status:, sort:,
          archived: archived ? 'true' : nil,
          open_review: open_review ? 'true' : nil
        }
        @transport.request_json('GET', '/newsletters', query:)
      end

      # Delete every unscheduled draft except those someone else is editing, which
      # are returned in locked.
      def delete_all_drafts
        @transport.request_json(
          'DELETE',
          '/newsletters',
          query: { status: 'draft', confirm: 'true' }
        )
      end

      # Delete up to 500 drafts by ID. Scheduled and sent newsletters and drafts
      # someone else is editing are returned in skipped, and unknown IDs in
      # not_found. Drafts someone else is editing are also returned in locked.
      def bulk_delete(newsletter_ids)
        @transport.request_json('POST', '/newsletters/bulk-delete',
                                json_body: { ids: Array(newsletter_ids) })
      end

      def render_preview(data)
        @transport.request_json('POST', '/newsletters/rendered-preview', json_body: data)
      end

      # Pass the same idempotency_key when retrying a create, so that BandTools
      # returns the newsletter it already made instead of creating another. Keys
      # use letters, digits, _ and -, up to 255 characters, and expire after 24
      # hours.
      def create(data, idempotency_key: nil)
        headers = idempotency_key.nil? ? nil : { 'Idempotency-Key' => idempotency_key }
        @transport.request_json('POST', '/newsletters', json_body: data, headers:)
      end

      def get(newsletter_id) = @transport.request_json('GET', "/newsletters/#{newsletter_id}")

      def update(newsletter_id, data)
        @transport.request_json('PATCH', "/newsletters/#{newsletter_id}", json_body: data)
      end

      # Delete a draft. Raises a 409 APIError with the code locked if someone else
      # is editing it, or conflict if it has been sent.
      def delete(newsletter_id) = @transport.request_none('DELETE', "/newsletters/#{newsletter_id}")

      def add_to_archive(newsletter_id)
        @transport.request_json('POST', "/newsletters/#{newsletter_id}/archive")
      end

      def remove_from_archive(newsletter_id)
        @transport.request_json('DELETE', "/newsletters/#{newsletter_id}/archive")
      end

      def duplicate(newsletter_id)
        @transport.request_json('POST', "/newsletters/#{newsletter_id}/duplicate")
      end

      def send_preview(newsletter_id, email_address)
        @transport.request_json(
          'POST',
          "/newsletters/#{newsletter_id}/preview",
          json_body: { email_address: }
        )
      end

      def send(newsletter_id)
        @transport.request_json('POST', "/newsletters/#{newsletter_id}/send")
      end

      def send_to_new_subscribers(newsletter_id)
        @transport.request_json('POST', "/newsletters/#{newsletter_id}/send-to-new-subscribers")
      end

      def schedule(newsletter_id, scheduled_for)
        @transport.request_json(
          'POST',
          "/newsletters/#{newsletter_id}/schedule",
          json_body: { scheduled_for: }
        )
      end

      def cancel_schedule(newsletter_id)
        @transport.request_json('DELETE', "/newsletters/#{newsletter_id}/schedule")
      end

      def appeal(newsletter_id)
        @transport.request_json('POST', "/newsletters/#{newsletter_id}/appeal")
      end

      def withdraw(newsletter_id)
        @transport.request_json('POST', "/newsletters/#{newsletter_id}/withdraw")
      end

      def deliveries(newsletter_id, page: nil, per_page: nil, filter: nil, q: nil)
        @transport.request_json(
          'GET',
          "/newsletters/#{newsletter_id}/deliveries",
          query: { page:, per_page:, filter:, q: }
        )
      end

      def pin(newsletter_id) = @transport.request_json('POST', "/newsletters/#{newsletter_id}/pin")

      def unpin(newsletter_id)
        @transport.request_json('DELETE', "/newsletters/#{newsletter_id}/pin")
      end

      def collaborators(newsletter_id)
        @transport.request_json('GET', "/newsletters/#{newsletter_id}/collaborators")
      end

      def invite_collaborator(newsletter_id, email_address)
        @transport.request_json(
          'POST',
          "/newsletters/#{newsletter_id}/collaborators",
          json_body: { email_address: }
        )
      end

      def resend_collaborator_invitation(newsletter_id, collaborator_id)
        @transport.request_json(
          'POST',
          "/newsletters/#{newsletter_id}/collaborators/#{collaborator_id}/resend"
        )
      end

      def revoke_collaborator(newsletter_id, collaborator_id)
        @transport.request_none(
          'DELETE',
          "/newsletters/#{newsletter_id}/collaborators/#{collaborator_id}"
        )
      end

      def acquire_lock(newsletter_id)
        @transport.request_json('POST', "/newsletters/#{newsletter_id}/lock")
      end

      def release_lock(newsletter_id)
        @transport.request_none('DELETE', "/newsletters/#{newsletter_id}/lock")
      end

      def refresh_lock(newsletter_id)
        @transport.request_json('PATCH', "/newsletters/#{newsletter_id}/lock/heartbeat")
      end

      def shared = @transport.request_json('GET', '/shared-newsletters')

      def upload_attachment(file_path, content_type: nil)
        upload = Transport::FileUpload.new('file', file_path, content_type)
        @transport.request_json('POST', '/newsletters/attachments', file_upload: upload)
      end
    end
  end
end
