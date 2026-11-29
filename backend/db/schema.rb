# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_02_18_010400) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "ai_ask_runs", force: :cascade do |t|
    t.text "answer"
    t.datetime "created_at", null: false
    t.text "error_message"
    t.datetime "heartbeat_at"
    t.text "question", null: false
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.string "user_id", null: false
    t.bigint "wedding_id", null: false
    t.index ["wedding_id", "created_at"], name: "index_ai_ask_runs_on_wedding_id_and_created_at"
    t.index ["wedding_id"], name: "index_ai_ask_runs_on_wedding_id"
  end

  create_table "guestbook_entries", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "guest_name", null: false
    t.boolean "is_public", default: true, null: false
    t.text "message", null: false
    t.datetime "updated_at", null: false
    t.bigint "wedding_id", null: false
    t.index ["wedding_id"], name: "index_guestbook_entries_on_wedding_id"
  end

  create_table "guests", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "dietary_notes"
    t.string "email"
    t.string "name", null: false
    t.string "phone"
    t.integer "plus_one_count", default: 0, null: false
    t.datetime "updated_at", null: false
    t.bigint "wedding_id", null: false
    t.index ["wedding_id"], name: "index_guests_on_wedding_id"
  end

  create_table "tasks", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "priority", default: 1, null: false
    t.integer "status", default: 0, null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.bigint "wedding_id", null: false
    t.index ["wedding_id"], name: "index_tasks_on_wedding_id"
  end

  create_table "weddings", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "date", null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.string "venue_name", null: false
  end

  add_foreign_key "ai_ask_runs", "weddings"
  add_foreign_key "guestbook_entries", "weddings"
  add_foreign_key "guests", "weddings"
  add_foreign_key "tasks", "weddings"
end
