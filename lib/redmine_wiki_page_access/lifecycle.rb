# frozen_string_literal: true

module RedmineWikiPageAccess
  # Keeps restrictions in step with Redmine: deleted pages, users leaving a
  # project or gaining Edit project, deleted users and projects. Each change
  # is recorded in the history.
  module Lifecycle
    module_function

    # A wiki page was deleted: drop it from every list. A list left empty
    # stays, so the user sees no wiki pages.
    def page_destroyed(page)
      return unless RedmineWikiPageAccess.ready?

      ::WikiPageAccessPage.where(:wiki_page_id => page.id).preload(:restriction).to_a.each do |row|
        restriction = row.restriction
        next if restriction.nil?

        before = restriction.snapshot
        # the page row is gone from wiki_pages already: keep its title
        before.each {|p| p['title'] ||= page.title if p['id'] == page.id}
        row.delete
        restriction.pages.reset
        ::WikiPageAccessChange.record(restriction, 'page_deleted', before, restriction.snapshot)
      end
      Access.reset!
    end

    # A membership was deleted: if the user is no longer a member of the
    # project, their restriction there goes.
    def member_destroyed(member)
      return unless RedmineWikiPageAccess.ready?

      return unless member.user_id && member.project_id
      return if ::Member.where(:user_id => member.user_id, :project_id => member.project_id).exists?

      ::WikiPageAccessRestriction.where(:principal_id => member.user_id, :project_id => member.project_id).
        each {|r| r.remove('member_left')}
    end

    # Deletes restrictions on users who are now administrators or have Edit
    # project in the project. Scope: a relation of restrictions.
    def sweep(scope = ::WikiPageAccessRestriction.all)
      return unless RedmineWikiPageAccess.ready?

      scope.preload(:project).to_a.each do |restriction|
        user = ::User.find_by(:id => restriction.principal_id)
        if user.nil?
          restriction.remove('user_deleted')
        elsif user.admin?
          restriction.remove('now_admin')
        elsif restriction.project && user.allowed_to?(:edit_project, restriction.project)
          restriction.remove('now_edit_project')
        end
      end
      Access.reset!
    end

    def user_destroyed(user)
      return unless RedmineWikiPageAccess.ready?

      ::WikiPageAccessRestriction.where(:principal_id => user.id).each {|r| r.remove('user_deleted')}
    end

    def project_destroyed(project)
      return unless RedmineWikiPageAccess.ready?

      ::WikiPageAccessRestriction.where(:project_id => project.id).destroy_all
      ::WikiPageAccessChange.where(:project_id => project.id).delete_all
      Access.reset!
    end
  end
end
