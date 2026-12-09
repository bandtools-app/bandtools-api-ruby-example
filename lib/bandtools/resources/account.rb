# frozen_string_literal: true

require_relative '../transport'

module BandTools
  module Resources
    class Account
      PAGES = %w[archive subscribe confirmation unsubscribe].freeze
      SOCIAL_PLATFORMS = %w[
        bandcamp
        bluesky
        facebook
        instagram
        soundcloud
        spotify
        tiktok
        x
        youtube
      ].freeze

      def initialize(transport)
        @transport = transport
      end

      def get = @transport.request_json('GET', '/account')

      def update(data) = @transport.request_json('PATCH', '/account', json_body: data)

      def update_social_links(links)
        validate_social_links!(links)
        update(account: { social_links: links })
      end

      def download_picture = @transport.request_bytes('GET', '/account/picture')

      def upload_picture(image_path)
        @transport.request_json('PUT', '/account/picture', file_upload: file_upload(image_path))
      end

      def delete_picture = @transport.request_none('DELETE', '/account/picture')

      def usage = @transport.request_json('GET', '/account/usage')

      def share = @transport.request_json('GET', '/account/share')

      def send_to_settings = @transport.request_json('GET', '/account/send-to-settings')

      def update_send_to_settings(data)
        @transport.request_json('PATCH', '/account/send-to-settings', json_body: data)
      end

      def regenerate_send_to_address
        @transport.request_json('POST', '/account/send-to-settings/regenerate')
      end

      def settings = @transport.request_json('GET', '/account/settings')

      def update_settings(data)
        @transport.request_json('PATCH', '/account/settings', json_body: data)
      end

      def newsletter_settings = @transport.request_json('GET', '/account/newsletter-settings')

      def update_newsletter_settings(data)
        @transport.request_json('PATCH', '/account/newsletter-settings', json_body: data)
      end

      def themes = @transport.request_json('GET', '/account/themes')

      def create_theme(data)
        @transport.request_json('POST', '/account/themes', json_body: data)
      end

      def theme(theme_id) = @transport.request_json('GET', "/account/themes/#{theme_id}")

      def update_theme(theme_id, data)
        @transport.request_json('PATCH', "/account/themes/#{theme_id}", json_body: data)
      end

      def delete_theme(theme_id)
        @transport.request_none('DELETE', "/account/themes/#{theme_id}")
      end

      def page_design(page)
        @transport.request_json('GET', "/account/#{page_slug(page)}-page")
      end

      def update_page_design(page, data)
        @transport.request_json('PATCH', "/account/#{page_slug(page)}-page", json_body: data)
      end

      def preview_page_design(page, data)
        @transport.request_json('POST', "/account/#{page_slug(page)}-page/preview", json_body: data)
      end

      def upload_page_background_image(page, image_path)
        @transport.request_none(
          'PUT',
          "/account/#{page_slug(page)}-page/background-image",
          file_upload: file_upload(image_path)
        )
      end

      def delete_page_background_image(page)
        @transport.request_none('DELETE', "/account/#{page_slug(page)}-page/background-image")
      end

      def confirmation_email = @transport.request_json('GET', '/account/confirmation-email')

      def update_confirmation_email(data)
        @transport.request_json('PATCH', '/account/confirmation-email', json_body: data)
      end

      def preview_confirmation_email(data)
        @transport.request_json('POST', '/account/confirmation-email/preview', json_body: data)
      end

      private

      def file_upload(path, content_type = nil)
        Transport::FileUpload.new('file', path, content_type)
      end

      def page_slug(page)
        slug = page.to_s
        return slug if PAGES.include?(slug)

        raise ArgumentError, "page must be one of: #{PAGES.join(', ')}"
      end

      def validate_social_links!(links)
        unsupported = links.keys.map(&:to_s) - SOCIAL_PLATFORMS
        return if unsupported.empty?

        raise ArgumentError, "social link platform must be one of: #{SOCIAL_PLATFORMS.join(', ')}"
      end
    end
  end
end
