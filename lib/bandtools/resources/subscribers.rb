# frozen_string_literal: true

require 'json'

require_relative '../transport'

module BandTools
  module Resources
    class Subscribers
      def initialize(transport)
        @transport = transport
      end

      def list(page: nil, per_page: nil, sort: nil, filter: nil, q: nil)
        @transport.request_json(
          'GET',
          '/subscribers',
          query: { page:, per_page:, sort:, filter:, q: }
        )
      end

      def activity(page: nil, per_page: nil, action: nil)
        @transport.request_json(
          'GET',
          '/subscribers/activity',
          query: { page:, per_page:, action: }
        )
      end

      # Returns an array of hashes for JSON, or the file text for CSV.
      def export(format: 'json')
        bytes = @transport.request_bytes('GET', '/subscribers/export', query: { format: })
        text = bytes.dup.force_encoding(Encoding::UTF_8)
        format.to_s == 'csv' ? text : JSON.parse(text)
      end

      def add(email_address)
        @transport.request_json('POST', '/subscribers', json_body: { email_address: })
      end

      def delete_all
        @transport.request_json('DELETE', '/subscribers', query: { confirm: 'true' })
      end

      # Remove up to 500 subscribers by ID. IDs not on the list are returned in not_found.
      def bulk_delete(subscriber_ids)
        @transport.request_json('POST', '/subscribers/bulk-delete',
                                json_body: { ids: Array(subscriber_ids) })
      end

      def get(subscriber_id)
        @transport.request_json('GET', "/subscribers/#{subscriber_id}")
      end

      def delete(subscriber_id)
        @transport.request_none('DELETE', "/subscribers/#{subscriber_id}")
      end

      def deliveries(subscriber_id, page: nil, per_page: nil, sort: nil)
        @transport.request_json(
          'GET',
          "/subscribers/#{subscriber_id}/deliveries",
          query: { page:, per_page:, sort: }
        )
      end

      def import_emails(email_addresses)
        @transport.request_json(
          'POST',
          '/subscribers/imports',
          json_body: { email_addresses: Array(email_addresses) }
        )
      end

      def import_csv(csv_path)
        upload = Transport::FileUpload.new('file', csv_path, 'text/csv')
        @transport.request_json('POST', '/subscribers/imports', file_upload: upload)
      end

      def import(import_id)
        @transport.request_json('GET', "/subscribers/imports/#{import_id}")
      end
    end
  end
end
