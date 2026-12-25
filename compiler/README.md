# compiler/

Luma製コンパイラ(C1)のLumaソースを置く場所。入口は `compiler/main.lm`(**未作成**)。

SH0(Issue #60)では、ディレクトリと手順(`bootstrap/README.md`)だけを用意した。Lexer・Parser などのLuma化は SH2 以降で、
段階の定義は `docs/spec/self_hosting.md` 7節、進み具合は `docs/selfhost/status.md`。

既存のRuby構成(`lib/luma/`)は C0(基準実装)として、そのまま残す。
