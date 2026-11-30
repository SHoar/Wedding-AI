# frozen_string_literal: true

class CreateAiAskRuns < ActiveRecord::Migration[8.0]
  def change
    create_table :ai_ask_runs do |t|
      t.references :wedding, null: false, foreign_key: true
      t.string :user_id, null: false
      t.text :question, null: false
      t.string :status, null: false, default: "pending"
      t.text :answer
      t.text :error_message
      t.datetime :heartbeat_at

      t.timestamps
    end

    add_index :ai_ask_runs, [:wedding_id, :created_at]
  end
end