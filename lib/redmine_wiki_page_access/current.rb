# frozen_string_literal: true

module RedmineWikiPageAccess
  # Per-request (and per-job) cache. Rails resets CurrentAttributes around
  # every request and every job, so nothing leaks between them.
  class Current < ActiveSupport::CurrentAttributes
    attribute :rules                 # user id => {wiki id => rule}
    attribute :users_by_page         # wiki id => {page id => [user names]}
  end
end
