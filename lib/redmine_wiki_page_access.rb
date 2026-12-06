# frozen_string_literal: true

# Plugin entry: applies the patches and checks at startup that they are all
# in place. Without them no restriction applies, so a missing patch is
# logged as an error.
module RedmineWikiPageAccess
  LOG_PREFIX = '[redmine_wiki_page_access]'

  # Redmine views this plugin overrides (app/views/wiki), with the SHA-256 of
  # the Redmine 6.1.6 originals they were copied from. A different original
  # means Redmine changed it: compare and update the copy.
  OVERRIDDEN_VIEWS = {
    'app/views/wiki/index.api.rsb' => 'b191bf543f0cedc52885f4788046854ca23adc5803ba74ea2ef30bef773fa01e',
    'app/views/wiki/show.api.rsb' => '726d55f7d0ebfaa76c9f48a52691ef5e4472da51ae24afafd117df8bd859a48e'
  }.freeze

  # False until the plugin's tables exist (during Redmine's own migrations,
  # before this plugin's migration has run): then the plugin does nothing.
  # The answer is kept for the process, except during a migration task,
  # where the tables can appear later. Missing tables outside a migration
  # are reported by self_check.
  def self.ready?
    return @ready unless @ready.nil?

    ready = ActiveRecord::Base.connection.table_exists?('wiki_page_access_pages')
    @ready = ready unless migrating?
    ready
  rescue StandardError
    false
  end

  # Forgets the kept answer of ready? (sandbox test).
  def self.reset_ready!
    @ready = nil
  end

  # True in a rake migration task (db:migrate, redmine:plugins:migrate).
  def self.migrating?
    return false unless defined?(::Rake) && ::Rake.respond_to?(:application)

    ::Rake.application.top_level_tasks.any? {|t| t.include?('migrate')}
  rescue StandardError
    false
  end

  # Redmine methods this plugin copies rather than wraps, with the SHA-256 of
  # their Redmine 6.1.6 source (from def to its end).
  COPIED_METHODS = {
    [::WikiController, :export] => '309414f82f881a1632e41591b0c571ba0d9f44a20ee5235b098ac9c17ef7d463'
  }.freeze

  # SHA-256 of a method's source as Redmine defines it (below any patch).
  def self.original_source_sha(klass, name)
    method = klass.instance_method(name)
    method = method.super_method while method.owner != klass && method.super_method
    file, line = method.source_location
    lines = File.readlines(file)[(line - 1)..]
    indent = lines.first[/\A */]
    finish = lines.index {|l| l.start_with?("#{indent}end")}
    Digest::SHA256.hexdigest(lines[0..finish].join)
  end

  def self.patch_map
    {
      ::WikiPage => Patches::WikiPagePatch,
      ::WikiPage.singleton_class => Patches::WikiPageClassPatch,
      ::Wiki => Patches::WikiPatch,
      ::WikiContentVersion.singleton_class => Patches::WikiContentVersionClassPatch,
      ::Mailer => Patches::MailerPatch,
      ::Member => Patches::MemberPatch,
      ::MemberRole => Patches::MemberRolePatch,
      ::Role => Patches::RolePatch,
      ::User => Patches::UserPatch,
      ::Project => Patches::ProjectPatch,
      ::WikiController => Patches::WikiControllerPatch,
      ::WikisController => Patches::WikisControllerPatch,
      ::AutoCompletesController => Patches::AutoCompletesControllerPatch,
      ::ApplicationHelper => Patches::ApplicationHelperPatch,
      ::WikiHelper => Patches::WikiHelperPatch,
      ::ProjectsHelper => Patches::ProjectsHelperPatch,
      ::Redmine::WikiFormatting::Macros::Definitions => Patches::MacrosPatch
    }
  end

  def self.apply_patches
    patch_map.each do |target, patch|
      target.prepend(patch) unless target.ancestors.include?(patch)
    end
    Hooks # load the view hooks
    self_check
  end

  # Returns the list of problems found (empty when all is well) and logs each.
  def self.self_check
    problems = []
    unless migrating? || ready?
      problems << 'its tables are missing (run redmine:plugins:migrate)'
    end
    patch_map.each do |target, patch|
      problems << "patch #{patch.name} is not applied to #{target}" unless target.ancestors.include?(patch)
    end
    {
      ::WikiPage => %i(visible? save_with_content), ::Wiki => %i(sidebar find_page),
      ::ApplicationHelper => %i(parse_wiki_links render_page_hierarchy),
      ::WikiHelper => %i(wiki_page_options_for_select wiki_page_wiki_options_for_select wiki_page_breadcrumb),
      ::ProjectsHelper => %i(project_settings_tabs),
      ::Redmine::WikiFormatting::Macros::Definitions => %i(macro_include macro_child_pages macro_recent_pages),
      ::Mailer => %i(wiki_content_added wiki_content_updated)
    }.each do |target, names|
      names.each do |name|
        problems << "#{target}##{name} no longer exists in Redmine" unless target.method_defined?(name)
      end
    end
    %i(update export find_existing_page find_existing_or_new_page load_pages_for_index).each do |name|
      unless ::WikiController.method_defined?(name) || ::WikiController.private_method_defined?(name)
        problems << "WikiController##{name} no longer exists in Redmine"
      end
    end
    COPIED_METHODS.each do |(klass, name), sha|
      if original_source_sha(klass, name) != sha
        problems << "#{klass}##{name} differs from the Redmine 6.1.6 original this plugin copies"
      end
    end
    OVERRIDDEN_VIEWS.each do |path, sha|
      file = Rails.root.join(path)
      actual = File.exist?(file) ? Digest::SHA256.file(file).hexdigest : 'missing'
      problems << "#{path} differs from the Redmine 6.1.6 original this plugin copies" if actual != sha
    end
    problems.each {|p| Rails.logger.error("#{LOG_PREFIX} #{p}: wiki page restrictions may not be enforced")}
    problems
  rescue StandardError => e
    Rails.logger.error("#{LOG_PREFIX} self-check failed: #{e.class}: #{e.message}")
    ["self-check failed: #{e.message}"]
  end
end
