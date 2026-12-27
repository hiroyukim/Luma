# frozen_string_literal: true

# 研究用プロトタイプ(Issue #85 / R1)。本体(lib/ compiler/ stdlib/)の一部ではない。
# 目的: 方式比較の「命令数」の指標と差分テストの形を示す。性能(壁時計)は測らない。
# 範囲: 文字・.・文字クラス・選択・連接・* + ? とその非貪欲形・捕捉/非捕捉グループ。
#       後方参照・先読み等は構文エラー(code付き)で拒否する。意味は leftmost-first(優先順位つき)。
# 禁止: Rubyの正規表現機能へ委譲しない(文字は Integer の配列=Unicodeスカラー値列で扱う)。外部gemを使わない。
module LumaResearch
  module RegexpProto
    # 構文エラー。code は安定した識別子、position は入力パターン内の文字位置(0始まり、Unicodeスカラー値単位)。
    class SyntaxError < StandardError
      attr_reader :code, :position

      def initialize(code, position)
        @code = code
        @position = position
        super("#{code} at #{position}")
      end
    end

    class BudgetExceeded < StandardError; end

    Program = Struct.new(:insts, :ngroups) do
      def size = insts.size
    end

    META = "\\.[]()|*+?".codepoints.freeze
    QUANTIFIERS = { "*".ord => :star, "+".ord => :plus, "?".ord => :quest }.freeze

    # パターンの文字(Unicodeスカラー値)の読み取り位置。
    class Reader
      attr_reader :pos

      def initialize(pattern)
        @chars = pattern.codepoints
        @pos = 0
      end

      def peek(offset = 0) = @chars[@pos + offset]
      def advance(count = 1) = (@pos += count)
      def eof? = @pos >= @chars.size
    end

    # 文字クラス `[...]` の解析。
    class ClassParser
      def initialize(reader)
        @rd = reader
      end

      def parse(open_pos)
        @rd.advance
        negated = @rd.peek == "^".ord
        @rd.advance if negated
        ranges = []
        loop do
          raise SyntaxError.new(:unterminated_class, open_pos) if @rd.eof?
          break if @rd.peek == "]".ord && !ranges.empty?

          ranges << read_range
        end
        @rd.advance
        [:class, ranges, negated]
      end

      private

      def read_range
        lo = class_char
        return [lo, lo] unless @rd.peek == "-".ord && @rd.peek(1) && @rd.peek(1) != "]".ord

        @rd.advance
        hi = class_char
        raise SyntaxError.new(:bad_class_range, @rd.pos - 1) if hi < lo

        [lo, hi]
      end

      def class_char
        ch = @rd.peek
        @rd.advance
        return ch unless ch == "\\".ord

        raise SyntaxError.new(:trailing_backslash, @rd.pos - 1) if @rd.eof?

        esc = @rd.peek
        @rd.advance
        esc
      end
    end

    # パターン(文字列)をASTへ。再帰下降。ASTは配列の木(不変として扱う)。
    class Parser
      attr_reader :groups

      def initialize(pattern)
        @rd = Reader.new(pattern)
        @groups = 0
      end

      def parse
        node = parse_alt
        raise SyntaxError.new(:unmatched_close_paren, @rd.pos) unless @rd.eof?

        node
      end

      private

      def parse_alt
        left = parse_cat
        while @rd.peek == "|".ord
          @rd.advance
          left = [:alt, left, parse_cat]
        end
        left
      end

      def parse_cat
        items = []
        items << parse_repeat until @rd.eof? || ["|".ord, ")".ord].include?(@rd.peek)
        items.empty? ? [:empty] : [:cat, items]
      end

      def parse_repeat
        atom = parse_atom
        kind = QUANTIFIERS[@rd.peek]
        return atom unless kind

        @rd.advance
        greedy = @rd.peek != "?".ord
        @rd.advance unless greedy
        raise SyntaxError.new(:nested_repeat, @rd.pos) if QUANTIFIERS.key?(@rd.peek)

        [kind, atom, greedy]
      end

      def parse_atom
        ch = @rd.peek
        pos = @rd.pos
        case ch
        when "(".ord then parse_group(pos)
        when "[".ord then ClassParser.new(@rd).parse(pos)
        when ".".ord then simple(:any)
        when "\\".ord then parse_escape(pos)
        when *QUANTIFIERS.keys then raise SyntaxError.new(:missing_repeat_argument, pos)
        else
          @rd.advance
          [:char, ch]
        end
      end

      def simple(kind)
        @rd.advance
        [kind]
      end

      def parse_group(pos)
        @rd.advance
        capture = !non_capturing_prefix(pos)
        index = capture ? (@groups += 1) : nil
        inner = parse_alt
        raise SyntaxError.new(:unmatched_open_paren, pos) unless @rd.peek == ")".ord

        @rd.advance
        capture ? [:group, index, inner] : inner
      end

      # `(?:` を読み飛ばして true。他の `(?` は未対応として拒否する。
      def non_capturing_prefix(pos)
        return false unless @rd.peek == "?".ord

        follow = @rd.peek(1)
        if follow == ":".ord
          @rd.advance(2)
          return true
        end
        code = ["=".ord, "!".ord, "<".ord].include?(follow) ? :unsupported_lookaround : :unsupported_group
        raise SyntaxError.new(code, pos)
      end

      def parse_escape(pos)
        @rd.advance
        ch = @rd.peek
        raise SyntaxError.new(:trailing_backslash, pos) if ch.nil?

        @rd.advance
        escaped(ch, pos)
      end

      def escaped(chr, pos)
        return [:char, { "n".ord => 10, "t".ord => 9 }[chr]] if ["n".ord, "t".ord].include?(chr)
        raise SyntaxError.new(:unsupported_backreference, pos) if chr.between?("1".ord, "9".ord)
        return [:char, chr] if META.include?(chr) || ["-".ord, "^".ord, "$".ord].include?(chr)

        raise SyntaxError.new(:unsupported_escape, pos)
      end
    end

    # AST -> 命令列(Pike/Thompson型のVM命令)。split は第1引数を優先する。
    class Compiler
      def initialize
        @code = []
      end

      def run(ast, ngroups)
        emit(:save, 0)
        gen(ast)
        emit(:save, 1)
        emit(:match)
        Program.new(@code.freeze, ngroups)
      end

      private

      def emit(*inst)
        @code << inst
        @code.size - 1
      end

      def gen(node)
        case node[0]
        when :char, :any, :class then emit(*node)
        when :cat then node[1].each { |child| gen(child) }
        when :alt then gen_alt(node)
        when :group then gen_group(node)
        when :star, :plus, :quest then gen_repeat(*node)
        end
      end

      def gen_group(node)
        emit(:save, node[1] * 2)
        gen(node[2])
        emit(:save, (node[1] * 2) + 1)
      end

      def gen_alt(node)
        split = emit(:split, nil, nil)
        first = @code.size
        gen(node[1])
        jmp = emit(:jmp, nil)
        second = @code.size
        gen(node[2])
        @code[split] = [:split, first, second]
        @code[jmp] = [:jmp, @code.size]
      end

      # 貪欲は「繰り返す側」を優先、非貪欲は「抜ける側」を優先する。
      def prefer(greedy, again, leave) = greedy ? [:split, again, leave] : [:split, leave, again]

      def gen_repeat(kind, atom, greedy)
        case kind
        when :star
          split = emit(:split, nil, nil)
          gen(atom)
          emit(:jmp, split)
          @code[split] = prefer(greedy, split + 1, @code.size)
        when :plus
          start = @code.size
          gen(atom)
          split = emit(:split, nil, nil)
          @code[split] = prefer(greedy, start, split + 1)
        when :quest
          split = emit(:split, nil, nil)
          gen(atom)
          @code[split] = prefer(greedy, split + 1, @code.size)
        end
      end
    end

    def self.compile(pattern)
      parser = Parser.new(pattern)
      ast = parser.parse
      Compiler.new.run(ast, parser.groups)
    end

    def self.consume?(inst, cpt)
      case inst[0]
      when :char then cpt == inst[1]
      when :any then cpt != 10
      when :class then inst[1].any? { |lo, hi| cpt.between?(lo, hi) } != inst[2]
      end
    end

    # 基準実装: 優先順位つき後戻り(定義どおりの探索)。
    # 空の繰り返しによる無限ループは、同じ位置での同じ split への再入(サイクル)を失敗とみなして防ぐ。
    class Backtracker
      attr_reader :steps

      def initialize(prog, text, budget)
        @insts = prog.insts
        @ncaps = (prog.ngroups + 1) * 2
        @text = text
        @budget = budget
        @steps = 0
        @onpath = {}
      end

      def search
        (0..@text.size).each do |start|
          found = run(0, start, Array.new(@ncaps))
          return found if found
        end
        nil
      end

      private

      def tick
        @steps += 1
        raise BudgetExceeded, "budget #{@budget}" if @steps > @budget
      end

      def run(addr, pos, caps)
        loop do
          tick
          inst = @insts[addr]
          case inst[0]
          when :char, :any, :class
            return nil unless pos < @text.size && RegexpProto.consume?(inst, @text[pos])

            pos += 1
            addr += 1
          when :save
            caps = caps.dup
            caps[inst[1]] = pos
            addr += 1
          when :jmp then addr = inst[1]
          when :split then return try_split(addr, pos, caps)
          when :match then return caps
          end
        end
      end

      def try_split(addr, pos, caps)
        key = [addr, pos]
        return nil if @onpath[key]

        @onpath[key] = true
        inst = @insts[addr]
        result = run(inst[1], pos, caps) || run(inst[2], pos, caps)
        @onpath.delete(key)
        result
      end
    end

    # 研究対象の方式: Pike VM(NFAシミュレーション。スレッドごとに捕捉位置を持つ)。
    # 同じ位置に同じ pc のスレッドは1つだけ残す(先着=高優先)。
    class PikeVM
      attr_reader :steps

      def initialize(prog, text)
        @insts = prog.insts
        @ncaps = (prog.ngroups + 1) * 2
        @text = text
        @steps = 0
        @marks = Array.new(@insts.size, -1)
      end

      def search
        matched = nil
        clist = []
        (0..@text.size).each do |idx|
          # 一致が見つかるまで、各位置で新しい開始スレッドを最低優先で足す(leftmost)
          add(clist, idx, 0, idx, Array.new(@ncaps)) if matched.nil?
          break if clist.empty?

          matched, clist = step(clist, idx, matched)
        end
        matched
      end

      private

      def step(clist, idx, matched)
        nlist = []
        clist.each do |pc, caps|
          @steps += 1
          inst = @insts[pc]
          if inst[0] == :match
            matched = caps
            break # これより低優先のスレッドは捨てる
          elsif idx < @text.size && RegexpProto.consume?(inst, @text[idx])
            add(nlist, idx + 1, pc + 1, idx + 1, caps)
          end
        end
        [matched, nlist]
      end

      # 空遷移(jmp/split/save)を辿ってスレッドを追加する。gen 世代で「この位置で訪問済みの pc」を管理する。
      def add(list, gen, addr, pos, caps)
        return if @marks[addr] == gen

        @marks[addr] = gen
        @steps += 1
        inst = @insts[addr]
        case inst[0]
        when :jmp then add(list, gen, inst[1], pos, caps)
        when :split
          add(list, gen, inst[1], pos, caps)
          add(list, gen, inst[2], pos, caps)
        when :save then add(list, gen, addr + 1, pos, caps.dup.tap { |copy| copy[inst[1]] = pos })
        else list << [addr, caps]
        end
      end
    end

    # 戻り値は [捕捉位置の配列(なければ nil), 実行した命令数]。
    def self.backtrack_search(prog, text, budget: 10_000_000)
      engine = Backtracker.new(prog, text, budget)
      [engine.search, engine.steps]
    end

    def self.pike_search(prog, text)
      engine = PikeVM.new(prog, text)
      [engine.search, engine.steps]
    end

    # 固定seedの決定的なパターン・入力の生成器(差分テスト用)。
    class Generator
      ATOMS = ["a", "b", "c", ".", "[ab]", "[^a]", "[a-c]", "あ", "[あ-い]"].freeze
      TEXT_ALPHABET = %w[a b c あ い].freeze

      def initialize(seed:)
        @rng = Random.new(seed)
      end

      def pattern(depth = 3)
        gen_alt(depth)
      end

      def text
        Array.new(@rng.rand(0..7)) { TEXT_ALPHABET[@rng.rand(TEXT_ALPHABET.size)] }.join
      end

      private

      def gen_alt(depth)
        s = gen_cat(depth)
        s += "|#{gen_cat(depth)}" if depth.positive? && @rng.rand(4).zero?
        s
      end

      def gen_cat(depth)
        Array.new(@rng.rand(1..3)) { gen_repeat(depth) }.join
      end

      def gen_repeat(depth)
        atom = gen_atom(depth)
        case @rng.rand(8)
        when 0 then "#{atom}*"
        when 1 then "#{atom}+"
        when 2 then "#{atom}?"
        when 3 then "#{atom}*?"
        when 4 then "#{atom}+?"
        else atom
        end
      end

      def gen_atom(depth)
        return ATOMS[@rng.rand(ATOMS.size)] if depth <= 0 || @rng.rand(3).positive?

        open = @rng.rand(3).zero? ? "(?:" : "("
        "#{open}#{gen_alt(depth - 1)})"
      end
    end
  end
end
