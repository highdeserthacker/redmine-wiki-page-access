# frozen_string_literal: true

# A page on a restriction's list, optionally with its child pages.
class WikiPageAccessPage < ApplicationRecord
  belongs_to :restriction, :class_name => 'WikiPageAccessRestriction', :inverse_of => :pages
  belongs_to :wiki_page
end
