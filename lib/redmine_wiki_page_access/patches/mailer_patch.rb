# frozen_string_literal: true

module RedmineWikiPageAccess
  module Patches
    # Notification mails (to watchers of a page or the whole wiki, members,
    # mentioned users): none about a page the recipient can't see.
    module MailerPatch
      def wiki_content_added(user, wiki_content)
        return unless wiki_content.page.visible?(user)

        super
      end

      def wiki_content_updated(user, wiki_content)
        return unless wiki_content.page.visible?(user)

        super
      end
    end
  end
end
