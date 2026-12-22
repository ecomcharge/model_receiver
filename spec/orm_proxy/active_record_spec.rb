require 'spec_helper'

describe ORMProxy::ActiveRecord do

  describe "#update_db" do
    let(:model)  { 'shops' }
    let(:updated_at) { Time.now.to_s }
    let(:attributes) { {'id' => 1, 'name' => 'test', 'updated_at' => updated_at} }
    let(:attrs_for_update) { {'name' => 'test', 'updated_at' => updated_at} }

    let(:proxy) { described_class.new(model, attributes) }

    context "when model class exists" do
      class Shop; end

      before do
        allow(Shop).to receive(:transaction).with(requires_new: true).and_yield
      end

      context "when record doesn't exist" do
        it "adds new record" do
          expect(Shop).to receive(:find_by_id).with(1).and_return(nil)
          expect(Shop).to receive(:create!).with(attributes, without_protection: true)

          proxy.update_db
        end

        context "and concurrent request creates record before create!" do
          let(:record) { double('record') }
          let(:record_not_unique_class) do
            defined?(ActiveRecord::RecordNotUnique) ? ActiveRecord::RecordNotUnique : Class.new(StandardError)
          end

          before do
            stub_const('ActiveRecord::RecordNotUnique', record_not_unique_class)
          end

          it "retries and updates existing record" do
            expect(Shop).to receive(:find_by_id).with(1).and_return(nil, record)
            expect(Shop).to receive(:create!).with(attributes, without_protection: true).and_raise(ActiveRecord::RecordNotUnique.new('duplicate key'))
            expect(record).to receive(:with_lock).and_yield
            expect(record).to receive(:respond_to?).and_return(true)
            expect(record).to receive(:updated_at).and_return(Time.now - 5 * 60)
            expect(record).to receive(:update_attributes).with(attrs_for_update, without_protection: true)

            proxy.update_db
          end

          it "raises error if RecordNotUnique happens twice" do
            expect(Shop).to receive(:find_by_id).with(1).and_return(nil, nil)
            expect(Shop).to receive(:create!).with(attributes, without_protection: true).twice.and_raise(ActiveRecord::RecordNotUnique.new('duplicate key'))

            expect { proxy.update_db }.to raise_error(ActiveRecord::RecordNotUnique)
          end
        end
      end

      context "when record already exists" do
        let(:record) { double('record') }

        it "updates record" do
          expect(Shop).to receive(:find_by_id).with(1).and_return(record)
          expect(record).to receive(:with_lock).and_yield
          expect(record).to receive(:respond_to?).and_return(true)
          expect(record).to receive(:updated_at).and_return(Time.now - 5*60)
          expect(record).to receive(:update_attributes).with(attrs_for_update, without_protection: true)

          proxy.update_db
        end

        context "and there outedated update" do
          let(:updated_at) { (Time.now - 10).to_s }

          it "skips outdated record update" do
            expect(Shop).to receive(:find_by_id).with(1).and_return(record)
            expect(record).to receive(:with_lock).and_yield
            expect(record).to receive(:respond_to?).and_return(true)
            expect(record).to receive(:updated_at).and_return(Time.now)
            expect(record).not_to receive(:update_attributes)

            proxy.update_db
          end
        end
      end

      context "when habtms is present" do
        class BrandsShop; end

        let(:record) { double('record', id: 1) }
        let(:relation) { double(:relation) }
        let(:attributes) { {'id' => 1, 'name' => 'test', 'updated_at' => updated_at, '_adds' => {'habtms' => {'brands' => ['1', '2']}}} }

        before do
          expect(Shop).to receive(:find_by_id).with(1).and_return(record)
          expect(record).to receive(:with_lock).and_yield
          expect(record).to receive(:update_attributes).with(attrs_for_update, without_protection: true)
        end

        it "deletes all habmts previous values and inserts new passed values" do
          expect(relation).to receive(:delete_all)
          expect(BrandsShop).to receive(:where).with(["shop_id = ?", 1]).and_return(relation)
          expect(BrandsShop).to receive(:create!).with({'shop_id' => 1, 'brand_id' => '1'}, without_protection: true)
          expect(BrandsShop).to receive(:create!).with({'shop_id' => 1, 'brand_id' => '2'}, without_protection: true)

          proxy.update_db
        end
      end

      context "when _model_name attribute present" do
        class NewModel; end

        let(:attributes) { { 'id' => 1, 'name' => 'test', 'updated_at' => updated_at, '_model_name' => 'NewModel' } }

        it "uses passed model name as model class" do
          allow(NewModel).to receive(:transaction).with(requires_new: true).and_yield
          expect(NewModel).to receive(:find_by_id).with(1).and_return(nil)
          expect(NewModel).to receive(:create!).with(attributes, without_protection: true)

          proxy.update_db
        end
      end
    end
  end

  describe "#destroy" do
    let(:model)  { 'shops' }
    let(:attributes) { {'id' => 1, 'name' => 'test'} }
    let(:attrs_for_update) { {'name' => 'test'} }
    let(:record) { double('record') }
    let(:records) { [record] }

    let(:proxy) { described_class.new(model, attributes) }

    context "when model class exists" do
      class Shop; end

      context "when primary key is present" do
        it "destroys by primary key" do
          expect(Shop).to receive(:primary_key).and_return('id')
          expect(Shop).to receive(:where).with('id' => 1).and_return(records)
          expect(record).to receive(:destroy!)

          proxy.destroy
        end
      end

      context "when primary key isn't present" do
        it "destroys by attributes" do
          expect(Shop).to receive(:primary_key).and_return(nil)
          expect(Shop).to receive(:where).with(attributes).and_return(records)
          expect(record).to receive(:destroy!)

          proxy.destroy
        end
      end
    end
  end
end
