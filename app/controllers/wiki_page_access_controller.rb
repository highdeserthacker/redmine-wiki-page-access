# frozen_string_literal: true

# Adds, edits and removes the wiki page restrictions of a project. Open to
# anyone with Edit project, when the Wiki module is on. The list itself is
# the Settings tab "Wiki Page Access".
class WikiPageAccessController < ApplicationController
  before_action :find_project_by_project_id, :check_manager
  before_action :find_restriction, :only => [:edit, :update, :destroy]

  helper :wiki

  def index
    redirect_to_tab
  end

  def new
    @restriction = WikiPageAccessRestriction.new(:project => @project)
    load_form
  end

  def create
    @restriction = WikiPageAccessRestriction.new(:project => @project)
    load_form
    principal_id = params[:principal_id].to_i
    unless @candidates.any? {|u| u.id == principal_id}
      flash.now[:error] = l(:rwpa_error_pick_user)
      return render(:new)
    end
    @restriction.principal_id = principal_id
    save_or_render(:new)
  end

  def edit
    load_form
  end

  def update
    load_form
    save_or_render(:edit)
  end

  def destroy
    @restriction.remove('removed')
    flash[:notice] = l(:notice_successful_delete)
    redirect_to_tab
  end

  private

  def check_manager
    return render_404 unless @project.module_enabled?(:wiki) && @project.wiki
    return deny_access unless User.current.allowed_to?(:edit_project, @project)

    true
  end

  def find_restriction
    @restriction = WikiPageAccessRestriction.where(:project_id => @project.id).find(params[:id])
  rescue ActiveRecord::RecordNotFound
    render_404
  end

  def redirect_to_tab
    redirect_to settings_project_path(@project, :tab => 'wiki_page_access')
  end

  def load_form
    @pages = @project.wiki.pages.reorder(:title).to_a
    @pages_by_parent = @pages.group_by(&:parent_id)
    @candidates = self.class.candidates(@project) if @restriction.new_record?
    @listed = @restriction.pages.to_h {|p| [p.wiki_page_id, p.include_children]}
  end

  # From the form: pages[id]=1 for ticked pages, children[id]=1 for their
  # "and child pages". Only pages of this wiki count.
  def submitted_list
    ids = @pages.map(&:id)
    ticked = (params[:pages] || {}).keys.map(&:to_i) & ids
    children = (params[:children] || {}).keys.map(&:to_i)
    ticked.to_h {|id| [id, children.include?(id)]}
  end

  def save_or_render(view)
    list = submitted_list
    if list.empty?
      @listed = {}
      flash.now[:error] = l(:rwpa_error_empty_list)
      return render(view)
    end
    @restriction.save_pages(list)
    flash[:notice] = l(:notice_successful_update)
    redirect_to_tab
  end

  public

  # Members who may be restricted: active users (not groups) whose
  # roles include View wiki pages, who aren't administrators, haven't Edit
  # project and have no restriction here yet.
  def self.candidates(project)
    taken = WikiPageAccessRestriction.where(:project_id => project.id).pluck(:principal_id)
    project.members.preload(:roles, :principal).map(&:principal).
      select {|u| u.is_a?(User) && u.active? && !u.admin? && !taken.include?(u.id)}.
      select {|u| u.allowed_to?(:view_wiki_pages, project) && !u.allowed_to?(:edit_project, project)}.
      sort_by {|u| u.name.downcase}
  end
end
