# frozen_string_literal: true

module Luma
  module MIR
    module EGraph
      # 項(抽出結果の木)。[:const, n] / [:leaf, 値] / [:add|:sub|:mul, 左, 右]。
      # 共有された部分項があると、木として展開すると指数的に大きくなる。表示は長さに上限を付け、評価は共有を1回だけ計算する。
      module Terms
        SYMBOLS = { add: "+", sub: "-", mul: "*" }.freeze
        MAX_TEXT = 120

        module_function

        def op_text(operator, left, right) = truncate("(#{left} #{SYMBOLS.fetch(operator)} #{right})")

        def truncate(text) = text.length > MAX_TEXT ? "#{text[0, MAX_TEXT - 3]}..." : text

        def render(term, memo = {}.compare_by_identity)
          memo[term] ||= case term.first
                         when :const, :leaf then term[1].to_s
                         else op_text(term.first, render(term[1], memo), render(term[2], memo))
                         end
        end

        # 葉の値をenv(葉の名前 → Int)から引いて評価する。Intは任意精度、Rubyの + - * をそのまま使える領域。
        def evaluate(term, env, memo = {}.compare_by_identity)
          return memo[term] if memo.key?(term)

          memo[term] = case term.first
                       when :const then term[1]
                       when :leaf then env.fetch(term[1])
                       else evaluate(term[1], env, memo).public_send(SYMBOLS.fetch(term.first).to_sym,
                                                                     evaluate(term[2], env, memo))
                       end
        end

        # 項に現れる葉の一覧(共有は1回だけ数える)。
        def leaves(term)
          seen = {}.compare_by_identity
          stack = [term]
          found = []
          until stack.empty?
            current = stack.pop
            next if seen.key?(current)

            seen[current] = true
            case current.first
            when :leaf then found << current[1]
            when :const then nil
            else stack.push(current[1], current[2])
            end
          end
          found.uniq
        end
      end
    end
  end
end
