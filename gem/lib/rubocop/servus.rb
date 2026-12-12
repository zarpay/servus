# frozen_string_literal: true

# The Servus RuboCop plugin. An app turns it on in its .rubocop.yml:
#
#   plugins:
#     - servus:
#         require_path: rubocop/servus
#
# It is loaded by RuboCop only, never by the Servus runtime.
require 'rubocop'

require_relative 'servus/plugin'
require_relative 'servus/code_catalog'
require_relative 'cop/servus/known_code'
require_relative 'cop/servus/no_initialize'
require_relative 'cop/servus/unchecked_response'
