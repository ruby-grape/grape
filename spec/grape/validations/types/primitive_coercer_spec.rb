# frozen_string_literal: true

describe Grape::Validations::Types::PrimitiveCoercer do
  subject { described_class.new(type, strict:) }

  let(:strict) { false }

  describe '#call' do
    context 'BigDecimal' do
      let(:type) { BigDecimal }

      it 'coerces to BigDecimal' do
        expect(subject.call(5)).to eq(BigDecimal('5'))
      end

      it 'coerces an empty string to nil' do
        expect(subject.call('')).to be_nil
      end
    end

    context 'Boolean' do
      let(:type) { Grape::API::Boolean }

      [true, 'true', 1].each do |val|
        it "coerces '#{val}' to true" do
          expect(subject.call(val)).to be(true)
        end
      end

      [false, 'false', 0].each do |val|
        it "coerces '#{val}' to false" do
          expect(subject.call(val)).to be(false)
        end
      end

      it 'returns an error when the given value cannot be coerced' do
        expect(subject.call(123)).to be_instance_of(Grape::Validations::Types::InvalidValue)
      end

      it 'coerces an empty string to nil' do
        expect(subject.call('')).to be_nil
      end
    end

    context 'DateTime' do
      let(:type) { DateTime }

      it 'coerces an empty string to nil' do
        expect(subject.call('')).to be_nil
      end
    end

    context 'Float' do
      let(:type) { Float }

      it 'coerces an empty string to nil' do
        expect(subject.call('')).to be_nil
      end
    end

    context 'Integer' do
      let(:type) { Integer }

      it 'coerces an empty string to nil' do
        expect(subject.call('')).to be_nil
      end

      it 'accepts non-nil value' do
        expect(subject.call(42)).to be_a(Integer)
      end

      it 'rejects a number with a fractional part' do
        [2.99, -0.5, BigDecimal('1.5'), Rational(3, 2), Float::INFINITY, Float::NAN].each do |number|
          expect(subject.call(number)).to be_instance_of(Grape::Validations::Types::InvalidValue)
        end
      end

      it 'coerces a whole number' do
        expect(subject.call(1.0)).to eq(1)
        expect(subject.call(-3.0)).to eq(-3)
        expect(subject.call(BigDecimal('7'))).to eq(7)
        expect(subject.call(1e20)).to eq(100_000_000_000_000_000_000)
      end
    end

    context 'Numeric' do
      let(:type) { Numeric }

      it 'coerces an empty string to nil' do
        expect(subject.call('')).to be_nil
      end

      it 'accepts a non-nil value' do
        expect(subject.call(42)).to be_a(Numeric) # in fact Integer
      end
    end

    context 'Time' do
      let(:type) { Time }

      it 'coerces an empty string to nil' do
        expect(subject.call('')).to be_nil
      end

      it 'coerces a valid date and time' do
        expect(subject.call('2024-02-29T10:00:00Z')).to eq(Time.utc(2024, 2, 29, 10))
        expect(subject.call('2026-12-18 10:00')).to eq(Time.new(2026, 12, 18, 10))
        expect(subject.call('10:00')).to be_a(Time)
      end

      # Time.parse rolls a day that the month does not have over into the next
      # month, so '2026-02-30' became March 2. Date and DateTime reject it.
      it 'rejects a date that does not exist' do
        ['2026-02-30', '2026-02-30T10:00:00', '2023-02-29', '2026-04-31', 'Feb 30 2026', '30-02-2026',
         '2026/02/30', 'Fri, 30 Feb 2026 10:00:00 GMT', '2026-02-30T10:00:00+02:00'].each do |val|
          expect(subject.call(val)).to be_instance_of(Grape::Validations::Types::InvalidValue), val
        end
      end

      it 'rejects a date without a year that the current year does not have' do
        ['Feb 30', 'April 31', '2/30'].each do |val|
          expect(subject.call(val)).to be_instance_of(Grape::Validations::Types::InvalidValue), val
        end
      end

      # A date without a year is read in the current year, which Time.parse
      # takes from Time.now and the calendar check from Date.today.
      it 'accepts Feb 29 without a year in a leap year' do
        allow(Time).to receive(:now).and_return(Time.new(2024, 6, 1))
        allow(Date).to receive(:today).and_return(Date.new(2024, 6, 1))

        expect(subject.call('Feb 29')).to eq(Time.new(2024, 2, 29))
      end

      it 'rejects Feb 29 without a year in a year that is not a leap year' do
        allow(Time).to receive(:now).and_return(Time.new(2023, 6, 1))
        allow(Date).to receive(:today).and_return(Date.new(2023, 6, 1))

        expect(subject.call('Feb 29')).to be_instance_of(Grape::Validations::Types::InvalidValue)
      end

      it 'rejects a day without a month that the current month does not have' do
        allow(Time).to receive(:now).and_return(Time.utc(2026, 2, 10))

        %w[30th 31].each do |val|
          expect(subject.call(val)).to be_instance_of(Grape::Validations::Types::InvalidValue), val
        end
        expect(subject.call('28th')).to be_a(Time)
      end

      it 'uses the current time in the input time zone when the year is missing' do
        allow(Time).to receive(:now).and_return(Time.utc(2023, 12, 31, 23, 30))
        expect(subject.call('Feb 29 10:00 +0200')).to eq(Time.new(2024, 2, 29, 10, 0, 0, '+02:00'))

        allow(Time).to receive(:now).and_return(Time.utc(2024, 1, 1, 0, 30))
        expect(subject.call('Feb 29 10:00 -0200')).to be_instance_of(Grape::Validations::Types::InvalidValue)
      end

      it 'rejects input with invalid encoding or an invalid time zone offset' do
        invalid_encoding = "2026-02-28\xFF".dup.force_encoding(Encoding::UTF_8)
        ['31 +2500', invalid_encoding].each do |val|
          expect(subject.call(val)).to be_instance_of(Grape::Validations::Types::InvalidValue)
        end
      end

      it 'checks older dates against the Gregorian calendar used by Time' do
        expect(subject.call('1500-02-29')).to be_instance_of(Grape::Validations::Types::InvalidValue)
        expect(subject.call('1582-10-10')).to eq(Time.new(1582, 10, 10))
        expect(subject.call('2026-02-31T24:00:00Z')).to be_instance_of(Grape::Validations::Types::InvalidValue)
        expect(subject.call('2026-02-28T24:00:00Z')).to eq(Time.utc(2026, 3, 1))
      end
    end

    context 'String' do
      let(:type) { String }

      it 'coerces to String' do
        expect(subject.call(10)).to eq('10')
      end

      it 'does not coerce an empty string to nil' do
        expect(subject.call('')).to eq('')
      end
    end

    context 'Symbol' do
      let(:type) { Symbol }

      it 'coerces an empty string to nil' do
        expect(subject.call('')).to be_nil
      end
    end

    context 'a type unknown in Dry-types' do
      let(:type) { Complex }

      it 'raises error on init' do
        expect(Grape::DryTypes::Params.constants).not_to include(type.name.to_sym)
        expect { subject }.to raise_error(/type `Complex` should support coercion/)
      end
    end

    context 'the strict mode' do
      let(:strict) { true }

      context 'Boolean' do
        let(:type) { Grape::API::Boolean }

        it 'returns an error when the given value is not Boolean' do
          expect(subject.call(1)).to be_instance_of(Grape::Validations::Types::InvalidValue)
        end

        it 'returns a value as it is when the given value is Boolean' do
          expect(subject.call(true)).to be(true)
        end
      end

      context 'BigDecimal' do
        let(:type) { BigDecimal }

        it 'returns an error when the given value is not BigDecimal' do
          expect(subject.call(1)).to be_instance_of(Grape::Validations::Types::InvalidValue)
        end

        it 'returns a value as it is when the given value is BigDecimal' do
          expect(subject.call(BigDecimal('0'))).to eq(BigDecimal('0'))
        end
      end
    end
  end
end
