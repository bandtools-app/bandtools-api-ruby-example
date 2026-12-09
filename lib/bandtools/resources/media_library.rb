# frozen_string_literal: true

module BandTools
  module Resources
    class MediaLibrary
      PATH = '/media-library'

      def initialize(transport)
        @transport = transport
      end

      def list(page: nil, per_page: nil, status: nil, type: nil, sort: nil, tags: nil,
               untagged: false)
        query = { page:, per_page:, status:, type:, sort:, untagged: untagged ? '1' : nil,
                  'tags[]' => tags }
        @transport.request_json('get', PATH, query:)
      end

      # Look up 1–40 files by Base64 MD5 checksum, byte size and content type.
      # Each file is a hash with :checksum, :byte_size and :content_type.
      def find_duplicates(files)
        @transport.request_json('post', "#{PATH}/duplicates", json_body: { files: })
      end

      def get(id)
        @transport.request_json('get', item_path(id))
      end

      def upload(file_path, tags: [], mode: 'inline', content_type: nil)
        fields = [['mode', mode]] + tags.map { |tag| ['tags[]', tag] }
        file_upload = Transport::FileUpload.new('file', file_path, content_type, fields)
        @transport.request_json_with_metadata('post', PATH, file_upload:)
      end

      def enrol(attachment_id, tags: [], mode: 'inline')
        body = { attachment_id:, tags:, mode: }
        @transport.request_json_with_metadata('post', PATH, json_body: body, upload: true)
      end

      def list_tags
        @transport.request_json('get', "#{PATH}/tags")
      end

      def storage
        @transport.request_json('get', "#{PATH}/storage")
      end

      def update_tags(id, tags:, lock_version:)
        @transport.request_json('patch', item_path(id), json_body: { tags:, lock_version: })
      end

      def remove(id)
        @transport.request_none('delete', item_path(id))
      end

      def download_url(id)
        @transport.request_redirect("#{item_path(id)}/download")
      end

      def thumbnail(id)
        @transport.request_bytes('get', "#{item_path(id)}/thumbnail")
      end

      def preview_url(id)
        @transport.request_redirect("#{item_path(id)}/preview")
      end

      def restore(id)
        @transport.request_json('post', "#{item_path(id)}/restore")
      end

      def purge(id)
        @transport.request_json_with_metadata('post', "#{item_path(id)}/purge")
      end

      def get_deletion(operation_id)
        id = URI.encode_uri_component(operation_id)
        @transport.request_json('get', "#{PATH}/deletions/#{id}")
      end

      private

      def item_path(id)
        "#{PATH}/#{URI.encode_uri_component(id)}"
      end
    end
  end
end
