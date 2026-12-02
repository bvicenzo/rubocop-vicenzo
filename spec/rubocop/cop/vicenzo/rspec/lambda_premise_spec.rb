# frozen_string_literal: true

RSpec.describe RuboCop::Cop::Vicenzo::RSpec::LambdaPremise, :rspec_config do
  describe 'offense detection' do
    context 'when the premise name is only known at runtime' do
      it 'registers no offense' do
        expect_no_offenses(<<~RUBY)
          shared_examples 'a shipment builder' do |name|
            let(name) { ->(status) { create(:shipment, status: status) } }

            it { expect(public_send(name).call(:shipped)).to be_shipped }
          end
        RUBY
      end
    end

    # Every fixture below invokes the premise, so the shape of the value is the only cause.
    context 'when the premise value is not a callable literal' do
      context 'and the callable is returned by a method call' do
        it 'registers no offense' do
          expect_no_offenses(<<~RUBY)
            describe Normalize do
              subject(:normalizer) { described_class.keeping_only_digits }

              it { expect(normalizer.call('12.345')).to eq('12345') }
            end
          RUBY
        end
      end

      context 'and the callable is a method object' do
        it 'registers no offense' do
          expect_no_offenses(<<~RUBY)
            describe Shipment do
              let(:builder) { method(:create) }

              it { expect(builder.call(:shipment)).to be_persisted }
            end
          RUBY
        end
      end

      context 'and the callable is nested inside the value' do
        it 'registers no offense' do
          expect_no_offenses(<<~RUBY)
            describe Job do
              let(:job) { Job.new(on_finish: -> { notifier.notify }) }

              it { expect(job.call).to be(true) }
            end
          RUBY
        end
      end

      context 'and the callable is not the last expression of the body' do
        it 'registers no offense' do
          expect_no_offenses(<<~RUBY)
            describe Handler do
              let(:handler) do
                log = ->(message) { messages << message }
                Handler.new(log: log)
              end

              it { expect(handler.call(event)).to be(true) }
            end
          RUBY
        end
      end

      context 'and the premise body is empty' do
        it 'registers no offense' do
          expect_no_offenses(<<~RUBY)
            describe Handler do
              let(:handler) {}

              it { expect(handler.call(event)).to be_nil }
            end
          RUBY
        end
      end

      context 'and the value is a plain collection' do
        it 'registers no offense' do
          expect_no_offenses(<<~RUBY)
            describe Row do
              let(:rows) { [create(:row), create(:row)] }

              it { expect(rows[0]).to be_valid }
            end
          RUBY
        end
      end

      context 'and the value is an empty collection' do
        it 'registers no offense' do
          expect_no_offenses(<<~RUBY)
            describe Shipment do
              let(:builders) { [] }

              it { expect(builders[0].call).to be_persisted }
            end
          RUBY
        end
      end

      context 'and the value is a hash mixing callables and plain values' do
        it 'registers no offense' do
          expect_no_offenses(<<~RUBY)
            describe Shipment do
              let(:builders) { { shipped: -> { create(:shipment, :shipped) }, status: :pending } }

              it { expect(builders[:shipped].call).to be_shipped }
            end
          RUBY
        end
      end

      context 'and the value is a hash spreading another hash' do
        it 'registers no offense' do
          expect_no_offenses(<<~RUBY)
            describe Shipment do
              let(:builders) { { **default_builders, shipped: -> { create(:shipment, :shipped) } } }

              it { expect(builders[:shipped].call).to be_shipped }
            end
          RUBY
        end
      end

      context 'and the value is an array mixing callables and plain values' do
        it 'registers no offense' do
          expect_no_offenses(<<~RUBY)
            describe Shipment do
              let(:builders) { [-> { create(:shipment, :shipped) }, :pending] }

              it { expect(builders[0].call).to be_shipped }
            end
          RUBY
        end
      end
    end

    context 'when the premise value is a callable literal' do
      context 'but the spec never invokes it' do
        context 'and it is not referenced at all' do
          it 'registers no offense' do
            expect_no_offenses(<<~RUBY)
              describe Report do
                let(:formatter) { ->(value) { value.to_s.upcase } }

                it { expect(Report.new.render).to eq('') }
              end
            RUBY
          end
        end

        context 'and it is only injected into the subject' do
          it 'registers no offense' do
            expect_no_offenses(<<~RUBY)
              describe Report do
                subject(:report) { described_class.new(rows: rows, formatter: formatter) }

                let(:rows) { %w[ada grace] }
                let(:formatter) { ->(value) { value.to_s.upcase } }

                it { expect(report.render).to eq('ADA GRACE') }
              end
            RUBY
          end
        end

        context 'and it is only passed to a method of the subject' do
          it 'registers no offense' do
            expect_no_offenses(<<~RUBY)
              describe Directory do
                subject(:directory) { described_class.new([newer, older]) }

                let(:sort_key) { ->(user) { user.created_at } }

                it { expect(directory.ordered_by(sort_key)).to eq([older, newer]) }
              end
            RUBY
          end
        end

        context 'and it is only passed to expect' do
          it 'registers no offense' do
            expect_no_offenses(<<~RUBY)
              describe Shipment do
                let(:dispatch) { -> { Shipment.dispatch(order) } }

                it { expect(dispatch).to change(order, :status) }
              end
            RUBY
          end
        end

        context 'and it is only curried' do
          it 'registers no offense' do
            expect_no_offenses(<<~RUBY)
              describe Calculator do
                let(:adder) { ->(left, right) { left + right } }

                it { expect(Calculator.apply(adder.curry)).to eq(3) }
              end
            RUBY
          end
        end

        context 'and a local variable with the same name is invoked' do
          it 'registers no offense' do
            expect_no_offenses(<<~RUBY)
              describe Report do
                let(:formatter) { ->(value) { value.to_s.upcase } }

                it 'formats through the formatter object' do
                  formatter = Formatter.new
                  expect(formatter.call('ada')).to eq('ADA')
                end
              end
            RUBY
          end
        end

        context 'and a block parameter with the same name is invoked' do
          it 'registers no offense' do
            expect_no_offenses(<<~RUBY)
              describe Report do
                let(:formatter) { ->(value) { value.to_s.upcase } }

                it { expect(Report.formatters.map { |formatter| formatter.call('ada') }).to eq(['ADA']) }
              end
            RUBY
          end
        end

        context 'and only a sibling group invokes the same name' do
          it 'registers no offense' do
            expect_no_offenses(<<~RUBY)
              describe Report do
                context 'when the formatter is injected' do
                  let(:formatter) { ->(value) { value.to_s.upcase } }

                  it { expect(Report.new(formatter: formatter).render).to eq('ADA') }
                end

                context 'when the default formatter is used' do
                  it { expect(formatter.call('ada')).to eq('ADA') }
                end
              end
            RUBY
          end
        end
      end

      context 'but the spec only forwards it as a block to another object' do
        context 'and the block takes no parameters' do
          it 'registers no offense' do
            expect_no_offenses(<<~RUBY)
              describe BotPredictionRetryMetrics do
                subject(:middleware) { described_class.new }

                let(:execution) { -> { :unchanged } }

                it { expect(middleware.call(nil, job, 'bot_prediction_retry') { execution.call }).to eq(:unchanged) }
              end
            RUBY
          end
        end

        context 'and the block hands its parameters over in order' do
          it 'registers no offense' do
            expect_no_offenses(<<~RUBY)
              describe Row do
                let(:builder) { ->(name, index) { build(:row, name: name, position: index) } }

                it { expect(%w[ada grace].each_with_index.map { |name, index| builder.(name, index) }).to all(be_valid) }
              end
            RUBY
          end
        end
      end

      context 'and the spec invokes it' do
        context 'and the literal is a stabby lambda with braces' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { -> { create(:shipment) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(builder.call).to be_persisted }
              end
            RUBY
          end
        end

        context 'and the literal is a stabby lambda with do/end' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) do
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]
                  -> do
                    create(:shipment)
                  end
                end

                it { expect(builder.call).to be_persisted }
              end
            RUBY
          end
        end

        context 'and the literal is a stabby lambda with parameters' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { ->(status) { create(:shipment, status: status) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(builder.call(:shipped)).to be_shipped }
              end
            RUBY
          end
        end

        context 'and the literal is a stabby lambda with numbered parameters' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { -> { create(:shipment, status: _1) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(builder.call(:shipped)).to be_shipped }
              end
            RUBY
          end
        end

        context 'and the literal is a stabby lambda reading it', :ruby34 do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { -> { create(:shipment, status: it) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(builder.call(:shipped)).to be_shipped }
              end
            RUBY
          end
        end

        context 'and the literal is a lambda call' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { lambda { |status| create(:shipment, status: status) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(builder.call(:shipped)).to be_shipped }
              end
            RUBY
          end
        end

        context 'and the literal is a proc call' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { proc { |status| create(:shipment, status: status) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(builder.call(:shipped)).to be_shipped }
              end
            RUBY
          end
        end

        context 'and the literal is Proc.new' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { Proc.new { |status| create(:shipment, status: status) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(builder.call(:shipped)).to be_shipped }
              end
            RUBY
          end
        end

        context 'and the literal is Proc.new on the root namespace' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { ::Proc.new { |status| create(:shipment, status: status) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(builder.call(:shipped)).to be_shipped }
              end
            RUBY
          end
        end

        context 'and the literal is the last of several expressions' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) do
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]
                  carrier = create(:carrier)
                  ->(status) { create(:shipment, carrier: carrier, status: status) }
                end

                it { expect(builder.call(:shipped)).to be_shipped }
              end
            RUBY
          end
        end

        context 'and it is invoked through call' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { ->(status) { create(:shipment, status: status) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: a premise declares a value, it does not build one on demand. If the records it builds differ only by a parameter, move that variation into the factory (a trait for the shared state, a transient for the parameter) and create each record where it is read. If it builds one premise in different flavours, declare one `let` per context or one trait per flavour. If it measures or computes something during the example, extract a helper to `spec/support`. If it defers a call to the unit under test, make the unit the subject and call the method in the example. Do not replace it with a `def` in the spec, a `before` that stores it, or a hash of builders.

                it { expect(builder.call(:shipped)).to be_shipped }
              end
            RUBY
          end
        end

        context 'and it is invoked through the .() shorthand' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { ->(status) { create(:shipment, status: status) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(builder.(:shipped)).to be_shipped }
              end
            RUBY
          end
        end

        context 'and it is invoked through brackets' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { ->(status) { create(:shipment, status: status) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(builder[:shipped]).to be_shipped }
              end
            RUBY
          end
        end

        context 'and it is invoked through yield' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { ->(status) { create(:shipment, status: status) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(builder.yield(:shipped)).to be_shipped }
              end
            RUBY
          end
        end

        context 'and it is invoked through safe navigation' do # ⚑ decision 1
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { ->(status) { create(:shipment, status: status) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(builder&.call(:shipped)).to be_shipped }
              end
            RUBY
          end
        end

        context 'and it is curried and then called' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { ->(status, carrier) { create(:shipment, status: status, carrier: carrier) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(builder.curry.call(:shipped).call(carrier)).to be_shipped }
              end
            RUBY
          end
        end

        context 'and it is curried and then invoked through brackets' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { ->(status, carrier) { create(:shipment, status: status, carrier: carrier) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(builder.curry[:shipped][carrier]).to be_shipped }
              end
            RUBY
          end
        end

        context 'and the invocation sits in another premise' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { ->(status) { create(:shipment, status: status) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]
                let(:shipment) { builder.call(:shipped) }

                it { expect(shipment).to be_shipped }
              end
            RUBY
          end
        end

        context 'and the invocation sits in a before hook' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { ->(status) { create(:shipment, status: status) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                before { builder.call(:shipped) }

                it { expect(Shipment.shipped).to be_present }
              end
            RUBY
          end
        end

        context 'and the invocation sits in an around hook' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { ->(status) { create(:shipment, status: status) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                around do |example|
                  builder.call(:shipped)
                  example.run
                end

                it { expect(Shipment.shipped).to be_present }
              end
            RUBY
          end
        end

        context 'and the invocation sits in an example' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { ->(status) { create(:shipment, status: status) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it 'is shipped' do
                  shipment = builder.call(:shipped)
                  expect(shipment).to be_shipped
                end
              end
            RUBY
          end
        end

        context 'and the invocation sits in a nested group' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { ->(status) { create(:shipment, status: status) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                context 'when it is shipped' do
                  it { expect(builder.call(:shipped)).to be_shipped }
                end
              end
            RUBY
          end
        end

        context 'and the invocation sits in a hook of an ancestor group' do # ⚑ decision 2
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                before { builder.call(:shipped) }

                context 'when it is shipped' do
                  let(:builder) { ->(status) { create(:shipment, status: status) } }
                  ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                  it { expect(Shipment.shipped).to be_present }
                end
              end
            RUBY
          end
        end

        context 'and the invocation sits in a premise of an ancestor group' do # ⚑ decision 2
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:shipment) { builder.call(:shipped) }

                context 'when it is shipped' do
                  let(:builder) { ->(status) { create(:shipment, status: status) } }
                  ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                  it { expect(shipment).to be_shipped }
                end
              end
            RUBY
          end
        end

        context 'and the invocation sits in an example of an ancestor group' do # ⚑ decision 2
          it 'registers no offense' do
            expect_no_offenses(<<~RUBY)
              describe Shipment do
                it { expect(builder.call(:shipped)).to be_shipped }

                context 'when it is shipped' do
                  let(:builder) { ->(status) { create(:shipment, status: status) } }

                  it { expect(Shipment.shipped).to be_present }
                end
              end
            RUBY
          end
        end

        context 'and it is invoked more than once' do
          it 'registers a single offense' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let(:builder) { ->(status) { create(:shipment, status: status) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                before { builder.call(:pending) }

                it { expect(builder.call(:shipped)).to be_shipped }
              end
            RUBY
          end
        end

        context 'and the premise is a let!' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let!(:builder) { ->(status) { create(:shipment, status: status) } }
                ^^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(builder.call(:shipped)).to be_shipped }
              end
            RUBY
          end
        end

        context 'and the premise is a let_it_be' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let_it_be(:builder) { ->(status) { create(:shipment, status: status) } }
                ^^^^^^^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(builder.call(:shipped)).to be_shipped }
              end
            RUBY
          end
        end

        context 'and the premise is a let_it_be!' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let_it_be!(:builder) { ->(status) { create(:shipment, status: status) } }
                ^^^^^^^^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(builder.call(:shipped)).to be_shipped }
              end
            RUBY
          end
        end

        context 'and the premise is named by a string' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                let('builder') { ->(status) { create(:shipment, status: status) } }
                ^^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(builder.call(:shipped)).to be_shipped }
              end
            RUBY
          end
        end

        context 'and the premise is a named subject' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                subject(:build) { -> { described_class.new } }
                ^^^^^^^^^^^^^^^ `build` is a method dressed as a premise: [...]

                it { expect(build.call).to be_a(described_class) }
              end
            RUBY
          end
        end

        context 'and the premise is a named subject!' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                subject!(:build) { -> { described_class.new } }
                ^^^^^^^^^^^^^^^^ `build` is a method dressed as a premise: [...]

                it { expect(build.call).to be_a(described_class) }
              end
            RUBY
          end
        end

        context 'and the premise is an anonymous subject' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                subject { -> { described_class.new } }
                ^^^^^^^ `subject` is a method dressed as a premise: [...]

                it { expect(subject.call).to be_a(described_class) }
              end
            RUBY
          end
        end

        context 'and the premise is an anonymous subject!' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Shipment do
                subject! { -> { described_class.new } }
                ^^^^^^^^ `subject` is a method dressed as a premise: [...]

                it { expect(subject.call).to be_a(described_class) }
              end
            RUBY
          end
        end

        context 'and the premise is declared in shared examples' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              shared_examples 'a shipment builder' do
                let(:builder) { ->(status) { create(:shipment, status: status) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(builder.call(:shipped)).to be_shipped }
              end
            RUBY
          end
        end

        context 'and the premise is declared in a shared context' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              shared_context 'with a shipment builder' do
                let(:builder) { ->(status) { create(:shipment, status: status) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                before { builder.call(:shipped) }
              end
            RUBY
          end
        end

        context 'and it is invoked inside a block handed to a receiverless call' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Report do
                let(:render) { -> { described_class.new.render } }
                ^^^^^^^^^^^^ `render` is a method dressed as a premise: [...]

                it { expect(query_count { render.call }).to be <= 3 }
              end
            RUBY
          end
        end

        context 'and a block handed to an object invokes it with arguments of its own' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe BotPredictionRetryMetrics do
                subject(:middleware) { described_class.new }

                let(:execution) { ->(status) { status } }
                ^^^^^^^^^^^^^^^ `execution` is a method dressed as a premise: [...]

                it { expect(middleware.call(nil, job, 'bot_prediction_retry') { execution.call(:retried) }).to eq(:retried) }
              end
            RUBY
          end
        end

        context 'and a block handed to an object invokes it with its parameters out of order' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Row do
                let(:builder) { ->(index, name) { build(:row, name: name, position: index) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(%w[ada grace].each_with_index.map { |name, index| builder.(index, name) }).to all(be_valid) }
              end
            RUBY
          end
        end

        context 'and a block handed to an object takes a splat parameter' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Row do
                let(:builder) { ->(name, index) { build(:row, name: name, position: index) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(%w[ada grace].each_with_index.map { |*row| builder.(*row) }).to all(be_valid) }
              end
            RUBY
          end
        end

        context 'and a block handed to an object does more than invoke it' do
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe BotPredictionRetryMetrics do
                subject(:middleware) { described_class.new }

                let(:execution) { -> { :unchanged } }
                ^^^^^^^^^^^^^^^ `execution` is a method dressed as a premise: [...]

                it 'returns what the job returned' do
                  outcome = middleware.call(nil, job, 'bot_prediction_retry') do
                    Rails.logger.info('running')
                    execution.call
                  end

                  expect(outcome).to eq(:unchanged)
                end
              end
            RUBY
          end
        end

        context 'and a block handed to an object invokes it with numbered parameters' do # ⚑ assumption 3
          it 'registers an offense on the premise definition' do
            expect_offense(<<~RUBY)
              describe Row do
                let(:builder) { ->(name) { build(:row, name: name) } }
                ^^^^^^^^^^^^^ `builder` is a method dressed as a premise: [...]

                it { expect(%w[ada grace].map { builder.(_1) }).to all(be_valid) }
              end
            RUBY
          end
        end
      end
    end

    context 'when the premise value is a collection of callable literals' do
      context 'but the spec never invokes an element' do
        context 'and an element is only read' do
          it 'registers no offense' do
            expect_no_offenses(<<~RUBY)
              describe Shipment do
                let(:builders) { { shipped: -> { create(:shipment, :shipped) }, pending: -> { create(:shipment) } } }

                it { expect(Shipment.build_with(builders[:shipped])).to be_shipped }
              end
            RUBY
          end
        end

        context 'and the collection is only passed as an argument' do
          it 'registers no offense' do
            expect_no_offenses(<<~RUBY)
              describe Shipment do
                let(:builders) { { shipped: -> { create(:shipment, :shipped) }, pending: -> { create(:shipment) } } }

                it { expect(Shipment.build_all(builders)).to all(be_persisted) }
              end
            RUBY
          end
        end

        context 'and an element is only forwarded as a block to another object' do
          it 'registers no offense' do
            expect_no_offenses(<<~RUBY)
              describe Shipment do
                let(:builders) { { shipped: -> { create(:shipment, :shipped) }, pending: -> { create(:shipment) } } }

                it { expect(Shipment.build_with { builders[:shipped].call }).to be_shipped }
              end
            RUBY
          end
        end
      end

      context 'and the spec invokes an element' do
        context 'and the collection is a hash' do
          context 'and the element is read through brackets' do
            it 'registers an offense on the premise definition' do
              expect_offense(<<~RUBY)
                describe Shipment do
                  let(:builders) { { shipped: -> { create(:shipment, :shipped) }, pending: -> { create(:shipment) } } }
                  ^^^^^^^^^^^^^^ `builders` is a method dressed as a premise: [...]

                  it { expect(builders[:shipped].call).to be_shipped }
                end
              RUBY
            end
          end

          context 'and the element is read through fetch' do
            it 'registers an offense on the premise definition' do
              expect_offense(<<~RUBY)
                describe Shipment do
                  let(:builders) { { shipped: -> { create(:shipment, :shipped) }, pending: -> { create(:shipment) } } }
                  ^^^^^^^^^^^^^^ `builders` is a method dressed as a premise: [...]

                  it { expect(builders.fetch(:shipped).call).to be_shipped }
                end
              RUBY
            end
          end

          context 'and the element is read through dig' do
            it 'registers an offense on the premise definition' do
              expect_offense(<<~RUBY)
                describe Shipment do
                  let(:builders) { { shipped: -> { create(:shipment, :shipped) }, pending: -> { create(:shipment) } } }
                  ^^^^^^^^^^^^^^ `builders` is a method dressed as a premise: [...]

                  it { expect(builders.dig(:shipped).call).to be_shipped }
                end
              RUBY
            end
          end
        end

        context 'and the collection is an array' do
          context 'and the element is read through brackets' do
            it 'registers an offense on the premise definition' do
              expect_offense(<<~RUBY)
                describe Shipment do
                  let(:builders) { [-> { create(:shipment, :shipped) }, -> { create(:shipment) }] }
                  ^^^^^^^^^^^^^^ `builders` is a method dressed as a premise: [...]

                  it { expect(builders[0].call).to be_shipped }
                end
              RUBY
            end
          end

          context 'and the element is read through fetch' do
            it 'registers an offense on the premise definition' do
              expect_offense(<<~RUBY)
                describe Shipment do
                  let(:builders) { [-> { create(:shipment, :shipped) }, -> { create(:shipment) }] }
                  ^^^^^^^^^^^^^^ `builders` is a method dressed as a premise: [...]

                  it { expect(builders.fetch(0).call).to be_shipped }
                end
              RUBY
            end
          end

          context 'and the element is read through dig' do
            it 'registers an offense on the premise definition' do
              expect_offense(<<~RUBY)
                describe Shipment do
                  let(:builders) { [-> { create(:shipment, :shipped) }, -> { create(:shipment) }] }
                  ^^^^^^^^^^^^^^ `builders` is a method dressed as a premise: [...]

                  it { expect(builders.dig(0).call).to be_shipped }
                end
              RUBY
            end
          end

          context 'and the element is read through first' do
            it 'registers an offense on the premise definition' do
              expect_offense(<<~RUBY)
                describe Shipment do
                  let(:builders) { [-> { create(:shipment, :shipped) }, -> { create(:shipment) }] }
                  ^^^^^^^^^^^^^^ `builders` is a method dressed as a premise: [...]

                  it { expect(builders.first.call).to be_shipped }
                end
              RUBY
            end
          end

          context 'and the element is read through last' do
            it 'registers an offense on the premise definition' do
              expect_offense(<<~RUBY)
                describe Shipment do
                  let(:builders) { [-> { create(:shipment) }, -> { create(:shipment, :shipped) }] }
                  ^^^^^^^^^^^^^^ `builders` is a method dressed as a premise: [...]

                  it { expect(builders.last.call).to be_shipped }
                end
              RUBY
            end
          end
        end
      end
    end
  end
end
