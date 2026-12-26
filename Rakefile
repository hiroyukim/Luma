# frozen_string_literal: true

# タスクの起動補助だけ(CLAUDE.md 第3節)。処理の実体は test/diff_main.rb と test/diff_harness.rb。
namespace :diff do
  { short: "短縮コーパスでC0/C1を比べる(通常テストと同じ範囲)",
    full: "完全なコーパスでC0/C1を比べる(時間がかかる。別タスク)",
    mutate: "C1のソースへ変異を入れ、差分テストが不一致を出すことを確かめる" }.each do |name, desc|
    desc desc
    task name do
      ruby "--disable-gems", "-Ilib", "-Itest", "test/diff_main.rb", name.to_s
    end
  end
end
