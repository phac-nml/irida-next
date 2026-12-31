# frozen_string_literal: true

require "test_helper"

module Irida
  module Querying
    class TreeTest < ActiveSupport::TestCase
      test "parses a single condition (no combinator) into a bare Condition" do
        tree = Tree.parse({ field: "puid", operator: "eq", value: "ATT1" })

        assert_equal Tree::Condition.new(field: "puid", operator: "eq", value: "ATT1"), tree
      end

      test "parses a condition with an array value (e.g. for in/between operators)" do
        tree = Tree.parse({ field: "puid", operator: "in", value: %w[ATT1 ATT2] })

        assert_equal Tree::Condition.new(field: "puid", operator: "in", value: %w[ATT1 ATT2]), tree
      end

      test "parses an or group of conditions" do
        tree = Tree.parse({
          combinator: :or,
          conditions: [
            { field: "a", operator: "eq", value: 1 },
            { field: "b", operator: "eq", value: 2 }
          ]
        })

        assert_equal :or, tree.combinator
        assert_equal 2, tree.children.size
        assert_equal "a", tree.children.first.field
      end

      test "accepts string keys and string combinators" do
        tree = Tree.parse({
          "combinator" => "or",
          "conditions" => [ { "field" => "a", "operator" => "eq", "value" => 1 } ]
        })

        assert_equal Tree::Group.new(combinator: :or, children: [ Tree::Condition.new(field: "a", operator: "eq", value: 1) ]),
                     tree
      end

      test "accepts permitted ActionController::Parameters" do
        params = ActionController::Parameters.new(
          combinator: "and", conditions: [ { field: "a", operator: "eq", value: 1 } ]
        ).permit!

        assert_equal :and, Tree.parse(params).combinator
      end

      test "conditions defaults its combinator to and when omitted" do
        tree = Tree.parse({
          conditions: [
            { field: "a", operator: "eq", value: 1 },
            { field: "b", operator: "eq", value: 2 }
          ]
        })

        assert_equal :and, tree.combinator
      end

      test "parses not as a single-entry group" do
        tree = Tree.parse({ combinator: :not, conditions: [ { field: "a", operator: "eq", value: 1 } ] })

        assert_equal :not, tree.combinator
        assert_equal 1, tree.children.size
      end

      test "not raises unless conditions has exactly one entry" do
        assert_raises Tree::InvalidNodeError do
          Tree.parse({ combinator: :not, conditions: [] })
        end

        assert_raises Tree::InvalidNodeError do
          Tree.parse({
            combinator: :not,
            conditions: [
              { field: "a", operator: "eq", value: 1 },
              { field: "b", operator: "eq", value: 2 }
            ]
          })
        end
      end

      test "groups nest several levels deep through their conditions entries" do
        tree = Tree.parse({
          combinator: :or,
          conditions: [
            { field: "a", operator: "eq", value: 1 },
            {
              combinator: :and,
              conditions: [
                { field: "b", operator: "eq", value: 2 },
                { combinator: :not, conditions: [ { field: "c", operator: "eq", value: 3 } ] }
              ]
            }
          ]
        })

        nested_and = tree.children.last
        assert_equal :and, nested_and.combinator
        assert_equal :not, nested_and.children.last.combinator
      end

      def nest(depth, condition: { field: "a", operator: "eq", value: 1 })
        return condition if depth.zero?

        { combinator: :and, conditions: [ nest(depth - 1, condition:) ] }
      end

      test "groups nest up to Tree::MAX_DEPTH levels deep" do
        tree = Tree.parse(nest(Tree::MAX_DEPTH))

        assert_kind_of Tree::Group, tree
      end

      test "raises when a tree is nested more than Tree::MAX_DEPTH levels deep" do
        assert_raises Tree::InvalidNodeError do
          Tree.parse(nest(Tree::MAX_DEPTH + 1))
        end
      end

      test "raises once a tree has more than Tree::MAX_CONDITIONS conditions" do
        conditions = Array.new(Tree::MAX_CONDITIONS) { { field: "a", operator: "eq", value: 1 } }
        assert_equal Tree::MAX_CONDITIONS, Tree.parse({ conditions: }).children.size

        assert_raises Tree::InvalidNodeError do
          Tree.parse({ conditions: conditions + [ { combinator: :not, conditions: [ conditions.first ] } ] })
        end
      end

      test "raises for a group with no conditions, top-level or nested" do
        [
          { conditions: [] },
          { combinator: :or },
          { combinator: :or, conditions: nil },
          { conditions: [ { field: "a", operator: "eq", value: 1 }, { combinator: :and, conditions: [] } ] }
        ].each do |params|
          assert_raises Tree::InvalidNodeError, params.inspect do
            Tree.parse(params)
          end
        end
      end

      test "raises for conditions that aren't an array of hashes" do
        [
          { conditions: { "0" => { field: "a", operator: "eq", value: 1 } } },
          { conditions: "x" },
          { conditions: [ "x" ] },
          { conditions: [ 1 ] },
          { conditions: [ nil ] },
          { conditions: [ [ { field: "a", operator: "eq", value: 1 } ] ] }
        ].each do |params|
          assert_raises Tree::InvalidNodeError, params.inspect do
            Tree.parse(params)
          end
        end
      end

      test "raises for a combinator that isn't a string or symbol" do
        [ 1, { "and" => true }, [ :and ] ].each do |combinator|
          assert_raises Tree::InvalidNodeError, combinator.inspect do
            Tree.parse({ combinator:, conditions: [ { field: "a", operator: "eq", value: 1 } ] })
          end
        end
      end

      test "raises for a condition without a field or operator name" do
        [
          { field: "a", value: 1 },
          { field: "", operator: "eq", value: 1 },
          { field: { "a" => 1 }, operator: "eq", value: 1 },
          { field: "a", operator: [ "eq" ], value: 1 }
        ].each do |params|
          assert_raises Tree::InvalidNodeError, params.inspect do
            Tree.parse(params)
          end
        end
      end

      test "raises for top-level params that aren't a hash" do
        [ "x", 1, [ { field: "a", operator: "eq", value: 1 } ] ].each do |params|
          assert_raises Tree::InvalidNodeError, params.inspect do
            Tree.parse(params)
          end
        end
      end

      test "raises when a node mixes a group and a condition" do
        assert_raises Tree::InvalidNodeError do
          Tree.parse({ field: "a", operator: "eq", value: 1, conditions: [] })
        end
      end

      test "raises for an unknown combinator" do
        assert_raises Tree::InvalidNodeError do
          Tree.parse({ combinator: :nope, conditions: [ { field: "a", operator: "eq", value: 1 } ] })
        end
      end

      test "raises for a non-empty hash matching neither the leaf nor group shape" do
        assert_raises Tree::InvalidNodeError do
          Tree.parse({ feild: "a", operator: "eq", value: 1 })
        end
      end

      test "raises for a malformed entry nested inside a group's conditions" do
        assert_raises Tree::InvalidNodeError do
          Tree.parse({ combinator: :or, conditions: [ { field: "a", operator: "eq", value: 1 }, {} ] })
        end
      end

      test "an empty params hash parses to an empty and-group" do
        tree = Tree.parse({})

        assert_equal :and, tree.combinator
        assert_empty tree.children
      end

      test "parses nil params the same as an empty hash" do
        assert_equal Tree.parse({}), Tree.parse(nil)
      end
    end
  end
end
