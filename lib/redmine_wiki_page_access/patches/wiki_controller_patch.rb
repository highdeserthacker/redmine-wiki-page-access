# frozen_string_literal: true

module RedmineWikiPageAccess
  module Patches
    # Wiki actions for restricted users: a hidden page behaves as if it didn't
    # exist (404), for every action and the REST API; the indexes and the
    # whole-wiki export list only allowed pages; new pages only under a page
    # listed with child pages; a page with child pages can't be deleted.
    module WikiControllerPatch
      def self.prepended(base)
        base.class_eval do
          before_action :rwpa_check_preview, :only => [:preview]
          before_action :rwpa_check_destroy, :only => [:destroy]
        end
      end

      def update
        page = @wiki.find_page(params[:id])
        return render_404 if page && !page.visible?

        super
      end

      # Copied from Redmine 6.1.6 WikiController#export (self-check compares
      # the original), with the page list narrowed. Wrapping it would hide
      # the pages from link resolution too, and links would show as new pages.
      def export
        allowed = RedmineWikiPageAccess::Access.allowed_ids(User.current, @wiki)
        return super if allowed.nil?

        @pages = @wiki.pages.
                          where(:id => allowed.to_a).
                          includes([:content, {:attachments => :author}]).
                          to_a
        respond_to do |format|
          format.html do
            export = render_to_string :action => 'export_multiple', :layout => false
            send_data(export, :type => 'text/html', :filename => "wiki.html")
          end
          format.pdf do
            send_file_headers! :type => 'application/pdf', :filename => "#{@project.identifier}.pdf"
          end
        end
      end

      # Core shows only the content's errors on the edit form and in API
      # responses: carry this plugin's page errors over.
      def render(*args, &block)
        rwpa_carry_page_errors
        super
      end

      private

      def render_validation_errors(objects)
        rwpa_carry_page_errors
        super
      end

      def find_existing_page
        page = @wiki.find_page(params[:id])
        return render_404 if page && !page.visible?

        super
      end

      def find_existing_or_new_page
        access = RedmineWikiPageAccess::Access
        restricted = access.restricted?(User.current, @project)
        if params[:id].blank? && restricted
          start = @wiki.find_page(@wiki.start_page)
          return redirect_to(project_wiki_index_path(@project)) if start.nil? || !start.visible?
        end
        page = @wiki.find_page(params[:id]) if params[:id].present?
        return render_404 if page && !page.visible?

        super
        return if performed? || !restricted || !@page.new_record?

        parent = params[:parent].present? ? @wiki.find_page(params[:parent].to_s) : nil
        render_404 unless parent && parent.visible? &&
                          access.child_visible_under?(User.current, @wiki.id, parent.id)
      end

      def load_pages_for_index
        super
        allowed = RedmineWikiPageAccess::Access.allowed_ids(User.current, @wiki)
        @pages = @pages.select {|p| allowed.include?(p.id)} if allowed
      end

      def rwpa_carry_page_errors
        return unless action_name == 'update' && @page && @content && @page.errors.any?

        messages = WikiPagePatch::ERROR_KEYS.map {|key| ::I18n.t(key)}
        @page.errors.full_messages.each do |message|
          next unless messages.include?(message)

          @content.errors.add(:base, message) unless @content.errors.full_messages.include?(message)
        end
      end

      def rwpa_check_preview
        page = @wiki.find_page(params[:id])
        render_404 if page && !page.visible?
      end

      def rwpa_check_destroy
        return unless RedmineWikiPageAccess::Access.restricted?(User.current, @project)
        return unless @page.descendants.any?

        render_403(:message => :rwpa_error_destroy_with_children)
      end
    end
  end
end
