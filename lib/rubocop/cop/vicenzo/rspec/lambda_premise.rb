# frozen_string_literal: true

require_relative 'mixin/premise_tracking'

module RuboCop
  module Cop
    module Vicenzo
      module RSpec
        # Do not store a callable in a premise and call it from the spec.
        #
        # A premise (`let`, `let!`, `let_it_be`, `subject`) declares the value an example starts from. A premise whose
        # value is a lambda or a proc the spec itself calls is not a value: it is a method dressed as a premise.
        #
        # 1. It takes arguments, so the declaration does not say which records exist; the reader has to find every
        #    call site and replay it.
        # 2. It hides creation behind an indirection exactly like a helper method would - the helper
        #    `Vicenzo/RSpec/LeakyDefinition` already keeps out of spec files.
        # 3. It is memoized, so the callable is shared, which invites state captured in its closure.
        #
        # There is always a static alternative, and the one to reach for depends on what the callable does. Replacing
        # it with a `def` in the spec, a `before` that stores it, or a hash of builders only moves the problem.
        #
        # Only callables written as a literal in the premise count - `-> {}`, `lambda {}`, `proc {}`, `Proc.new {}`,
        # or a hash or array holding nothing but those - and only when the spec invokes them (`call`, `.()`, `[]`,
        # `yield`, after a `curry` or after reading one element of the collection). A callable handed to the unit
        # under test is data, like a string or a number: the spec never calls it, production code does. A callable
        # that a method returns is the unit under test itself, and calling it is the test. A block that only hands its
        # parameters over to the callable (`middleware.call(job) { execution.call }`) is the same as passing it with
        # `&`, so the object receiving the block is the one calling it.
        #
        # @example
        #   # bad - the records differ by a parameter
        #
        #   let(:warehouse_at) do
        #     ->(address_trait, name) { create(:warehouse, name:, address: create(:address, address_trait)) }
        #   end
        #   let(:stops) { [build(:stop, warehouse: warehouse_at.(:downtown, 'Central'))] }
        #
        #   # good - the variation lives in the factory, the record is created where it is read
        #
        #   let(:stops) { [build(:stop, warehouse: create(:warehouse, name: 'Central', at: :downtown))] }
        #
        # @example
        #   # bad - one premise in different flavours
        #
        #   let(:order_builder) { ->(status:) { create(:order, status:) } }
        #   let(:shipped_order) { order_builder.call(status: :shipped) }
        #
        #   # good - one trait per flavour, or one `let` per context
        #
        #   let(:shipped_order) { create(:order, :shipped) }
        #
        # @example
        #   # bad - measuring something during the example
        #
        #   let(:count_queries) { -> { QueryCounter.count { get orders_path } } }
        #
        #   it { expect(count_queries.call).to be <= 3 }
        #
        #   # good - a helper in `spec/support`, read explicitly by the example
        #
        #   it { expect(query_count { get orders_path }).to be <= 3 }
        #
        # @example
        #   # bad - the subject defers a call to the unit under test
        #
        #   subject(:query) { -> { described_class.call } }
        #
        #   it { expect { query.call }.not_to raise_error }
        #
        #   # good - the unit is the subject, and the example calls it
        #
        #   subject(:query) { described_class.new }
        #
        #   it { expect { query.call }.not_to raise_error }
        #
        # @example
        #   # good - the callable is handed to the unit under test, which is the one calling it
        #
        #   subject(:report) { Report.new(rows:, formatter:) }
        #
        #   let(:formatter) { ->(value) { value.to_s.upcase } }
        class LambdaPremise < RuboCop::Cop::RSpec::Base
          include PremiseTracking

          MSG = '`%<name>s` is a method dressed as a premise: a premise declares a value, it does not build one on ' \
                'demand. If the records it builds differ only by a parameter, move that variation into the factory ' \
                '(a trait for the shared state, a transient for the parameter) and create each record where it is ' \
                'read. If it builds one premise in different flavours, declare one `let` per context or one trait ' \
                'per flavour. If it measures or computes something during the example, extract a helper to ' \
                '`spec/support`. If it defers a call to the unit under test, make the unit the subject and call ' \
                'the method in the example. Do not replace it with a `def` in the spec, a `before` that stores it, ' \
                'or a hash of builders.'

          # `.()` is `call` in the AST.
          INVOKERS = %i[call [] yield].freeze
          CURRY = Set[:curry].freeze
          ELEMENT_READERS = Set[:[], :fetch, :dig, :first, :last].freeze

          # @!method callable_literal?(node)
          def_node_matcher :callable_literal?, <<~PATTERN
            (any_block
              {
                (lambda)
                (send nil? {:lambda :proc})
                (send (const {nil? cbase} :Proc) :new)
              }
              ...
            )
          PATTERN

          # @!method callable_collection?(node)
          #   A hash or an array holding nothing but callable literals - at least one, and no splat.
          def_node_matcher :callable_collection?, <<~PATTERN
            {
              (hash (pair _ #callable_literal?)+)
              (array #callable_literal?+)
            }
          PATTERN

          # @!method premise_reference?(node, name)
          #   A bare call to the premise. A local variable or a block parameter with the same name is a `lvar`, so it
          #   never passes for the premise.
          def_node_matcher :premise_reference?, <<~PATTERN
            (send nil? %1)
          PATTERN

          # @!method read_from_premise?(node, name, methods)
          #   A call on the premise that hands back something to invoke: `name.curry`, `name[:key]`, `name.first`.
          def_node_matcher :read_from_premise?, <<~PATTERN
            (call (send nil? %1) %2 ...)
          PATTERN

          def on_block(node)
            return unless spec_group?(node)

            each_child_block(node) do |child|
              check_premise(child, node) if premise?(child)
            end
          end

          alias on_numblock on_block

          private

          def check_premise(premise, group)
            name = declared_name(premise)
            kind = callable_kind(value_of(premise))

            return if name.nil? || kind.nil?
            return unless invoked?(name, kind, visible_scopes(group))

            add_offense(premise.send_node, message: format(MSG, name:))
          end

          # An anonymous `subject!` is still read as `subject`.
          def declared_name(premise)
            name = premise_name(premise)&.to_sym

            name == :subject! ? :subject : name
          end

          # The value is the last expression of the premise body.
          def value_of(premise)
            body = premise.body

            body&.begin_type? ? body.children.last : body
          end

          def callable_kind(value)
            return :callable if callable_literal?(value)

            :collection if callable_collection?(value)
          end

          # Where the premise can be invoked from: the group declaring it, with everything below it, and the hooks
          # and premises of its ancestors, which run in its scope - the "abstract let" shape. The ancestors' examples
          # do not: they never see a premise declared below them.
          def visible_scopes(group)
            ancestors = group.each_ancestor(:any_block).select { |ancestor| spec_group?(ancestor) }

            [group, *ancestors.flat_map { |ancestor| inherited_definitions(ancestor) }]
          end

          def inherited_definitions(group)
            definitions = []

            each_child_block(group) { |child| definitions << child if hook?(child) || premise?(child) }

            definitions
          end

          def invoked?(name, kind, scopes)
            scopes.any? do |scope|
              scope.each_node(:call).any? { |node| invocation?(node, name, kind) && !forwarded_block?(node) }
            end
          end

          def invocation?(node, name, kind)
            return false unless INVOKERS.include?(node.method_name)

            receiver = node.receiver

            if kind == :callable
              premise_reference?(receiver, name) || read_from_premise?(receiver, name, CURRY)
            else
              read_from_premise?(receiver, name, ELEMENT_READERS)
            end
          end

          # `middleware.call(job) { execution.call }` and `rows.map { |row| builder.(row) }` hand the callable to
          # another object, as `&execution` and `&builder` would: the spec does not call it, the object does. A block
          # handed to a receiverless call - a helper such as `query_count { report.call }`, or `expect { ... }` -
          # still has the spec calling it.
          def forwarded_block?(invocation)
            block = invocation.parent

            return false unless block.block_type? && block.body.equal?(invocation) && block.receiver

            forwards_parameters?(block, invocation.arguments)
          end

          def forwards_parameters?(block, arguments)
            parameters = block.arguments.children

            return false unless parameters.all?(&:arg_type?) && parameters.size == arguments.size

            parameters.zip(arguments).all? do |parameter, argument|
              argument.lvar_type? && argument.children.first == parameter.name
            end
          end
        end
      end
    end
  end
end
