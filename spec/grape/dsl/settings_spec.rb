# frozen_string_literal: true

describe Grape::DSL::Settings do
  subject { dummy_class.new }

  let(:dummy_class) do
    Class.new do
      include Grape::DSL::Settings

      def with_namespace(&)
        within_namespace(&)
      end

      def reset_validations!; end
    end
  end

  describe '#global_setting' do
    it 'sets a value globally' do
      subject.global_setting :some_thing, :foo_bar
      expect(subject.global_setting(:some_thing)).to eq :foo_bar
      subject.with_namespace do
        subject.global_setting :some_thing, :foo_bar_baz
        expect(subject.global_setting(:some_thing)).to eq :foo_bar_baz
      end
      expect(subject.global_setting(:some_thing)).to eq(:foo_bar_baz)
    end
  end

  describe '#route_setting' do
    it 'sets a value until the end of a namespace' do
      subject.with_namespace do
        subject.route_setting :some_thing, :foo_bar
        expect(subject.route_setting(:some_thing)).to eq :foo_bar
      end
      expect(subject.route_setting(:some_thing)).to be_nil
    end
  end

  describe '#namespace_setting' do
    it 'sets a value until the end of a namespace' do
      subject.with_namespace do
        subject.namespace_setting :some_thing, :foo_bar
        expect(subject.namespace_setting(:some_thing)).to eq :foo_bar
      end
      expect(subject.namespace_setting(:some_thing)).to be_nil
    end

    it 'resets values after leaving nested namespaces' do
      subject.with_namespace do
        subject.namespace_setting :some_thing, :foo_bar
        expect(subject.namespace_setting(:some_thing)).to eq :foo_bar
        subject.with_namespace do
          expect(subject.namespace_setting(:some_thing)).to be_nil
        end
        expect(subject.namespace_setting(:some_thing)).to eq :foo_bar
      end
      expect(subject.namespace_setting(:some_thing)).to be_nil
    end
  end

  describe 'inheritable scalar accessors' do
    it 'inherits values from surrounding namespace' do
      subject.with_namespace do
        subject.inheritable_setting.format = :foo_bar
        expect(subject.inheritable_setting.format).to eq :foo_bar
        subject.with_namespace do
          expect(subject.inheritable_setting.format).to eq :foo_bar
          subject.inheritable_setting.format = :foo_baz
          expect(subject.inheritable_setting.format).to eq :foo_baz
        end
        expect(subject.inheritable_setting.format).to eq :foo_bar
      end
    end
  end

  describe 'stackable accessors' do
    it 'stacks values from surrounding namespace' do
      subject.with_namespace do
        subject.inheritable_setting.add_helper(:foo_bar)
        expect(subject.inheritable_setting.helpers).to eq [:foo_bar]
        subject.with_namespace do
          subject.inheritable_setting.add_helper(:foo_baz)
          expect(subject.inheritable_setting.helpers).to eq %i[foo_bar foo_baz]
        end
        expect(subject.inheritable_setting.helpers).to eq [:foo_bar]
      end
    end
  end

  describe 'complex scenario' do
    it 'plays well' do
      objs = Array.new(3) { dummy_class.new }

      objs.zip(%i[obj1 obj2 obj3]).each do |obj, helper|
        copy = obj.with_namespace do
          obj.inheritable_setting.add_helper(helper)
          expect(obj.inheritable_setting.helpers).to eq [helper]
          obj.inheritable_setting.point_in_time_copy
        end

        expect(obj.inheritable_setting.helpers).to eq []
        expect(copy.helpers).to eq [helper]
      end
    end
  end
end
