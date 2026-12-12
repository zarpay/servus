# frozen_string_literal: true

module RuboCop
  module Cop
    module Servus
      # Assignments on consecutive lines line up the = of their operators, so
      # `=`, `||=` and `+=` end in the same column. An assignment with no
      # neighbour takes one space before its operator.
      #
      # A group is a run of assignment statements in the same body, each on
      # the line below the one before; only the last may span several lines. A blank line, a comment
      # or any other statement ends the group. Assignments inside a nested
      # block or call are never compared with the ones around them.
      #
      # @example
      #   # bad
      #   name = 'Ada'
      #   email_address = 'ada@example.com'
      #
      #   # good
      #   name          = 'Ada'
      #   email_address = 'ada@example.com'
      #
      #   # bad: not consecutive, so no alignment
      #   subscriber = new
      #   subscribe(subscriber)
      #   @attached  = true
      class AlignedAssignments < Base
        extend AutoCorrector

        MSG         = 'Align the operators of consecutive assignments.'
        MSG_SINGLE  = 'Use one space before the operator of a lone assignment.'
        ASSIGNMENTS = %i[lvasgn ivasgn cvasgn gvasgn casgn masgn op_asgn or_asgn and_asgn].freeze

        def on_begin(node)
          groups(node.children).each { |group| check(group) }
        end
        alias on_kwbegin on_begin

        private

        def groups(statements)
          statements.slice_when { |previous, current| !continues?(previous, current) }
                    .select { |group| group.all? { |statement| operator(statement) } }
        end

        # Only a one-line assignment is followed by another in its group, so
        # every aligned operator sits on the line below the one before it.
        def continues?(previous, current)
          operator(previous) && operator(current) && previous.single_line? &&
            current.first_line == previous.last_line + 1
        end

        # The assignment operator, when it sits on the statement's first line.
        def operator(node)
          range = assignment_operator(node)
          range if range && range.line == node.first_line
        end

        def assignment_operator(node)
          return node.loc.operator if ASSIGNMENTS.include?(node.type)
          return unless node.send_type? && node.assignment_method?

          node.loc.operator
        end

        def check(group)
          gaps    = group.map { |node| gap(node) }
          target  = gaps.map { |space, operator| space.column + 1 + operator.size }.max
          message = group.size == 1 ? MSG_SINGLE : MSG

          gaps.each { |space, operator| align(space, operator, target, message) }
        end

        # Pads +space+ so +operator+ ends in column +target+.
        def align(space, operator, target, message)
          wanted = target - operator.size - space.column
          return if space.size == wanted

          add_offense(operator, message: message) { |corrector| corrector.replace(space, ' ' * wanted) }
        end

        # The whitespace before the operator, and the operator.
        def gap(node)
          op     = operator(node)
          source = processed_source.buffer.source
          start  = op.begin_pos
          start -= 1 while start.positive? && source[start - 1] == ' '

          [Parser::Source::Range.new(processed_source.buffer, start, op.begin_pos), op]
        end
      end
    end
  end
end
