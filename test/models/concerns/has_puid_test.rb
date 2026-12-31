# frozen_string_literal: true

require "test_helper"

class HasPuidTest < ActiveSupport::TestCase
  def setup
    @project = projects(:project1)
    @sample = samples(:sample1)
  end

  test "generate_puid" do
    puid = @sample.puid

    @sample.generate_puid
    assert_equal puid, @sample.puid

    sample = Sample.new

    assert_nil sample.puid
    sample.generate_puid
    assert sample.puid
  end

  test "model_prefix" do
    assert_nothing_raised do
      Sample.model_prefix
    end

    assert_raises(NotImplementedError) do
      Namespace.model_prefix
    end
  end

  test "model_prefix must be implemented by the including model" do
    model = Class.new(ApplicationRecord) do
      self.table_name = "samples"
      include HasPuid
    end

    assert_raises(NotImplementedError) { model.model_prefix }
  end

  test "non-puid uniqueness violations are re-raised without regenerating the puid" do
    sample = Sample.new(name: @sample.name, project_id: @sample.project_id)
    sample.generate_puid
    puid = sample.puid

    assert_raises(ActiveRecord::RecordNotUnique) { sample.save(validate: false) }
    assert_equal puid, sample.puid
  end

  test "dup" do
    clone = @sample.dup

    assert @sample.puid
    assert_nil clone.puid
  end

  test "puid conflict retry" do
    puid = @sample.puid

    @sample.generate_puid
    assert_equal puid, @sample.puid

    sample = Sample.new(name: "#{@sample.name} copy", puid: puid, project_id: @sample.project_id)

    assert_equal puid, sample.puid
    sample.save

    assert_not_equal puid, sample.puid
  end
end
