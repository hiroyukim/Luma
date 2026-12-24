# frozen_string_literal: true

module Luma
  module Bytecode
    module Serializer
      # JSONの各値の形を確かめる小さな部品。違反はLUMA-B004(形の不正)。意味(範囲・型)はVerifierが見る。
      module Fields
        INTEGER_FORMAT = /\A(?:0|-?[1-9][0-9]*)\z/
        TYPE_NAME_FORMAT = /\A[A-Za-z_][A-Za-z0-9_\[\],]{0,127}\z/

        private

        def fail_with(code, message)
          raise CompileError, Diagnostic.new(code: code, message: message, primary_span: nil)
        end

        def malformed(message) = fail_with("LUMA-B004", "malformed bytecode: #{message}")

        def list(hash, key)
          value = hash[key]
          malformed("#{key} must be an array") unless value.is_a?(Array)
          value
        end

        def natural(hash, key, what)
          value = hash[key]
          malformed("#{what} must be a non-negative integer") unless value.is_a?(Integer) && value >= 0
          value
        end

        def object(value, what)
          malformed("#{what} must be an object") unless value.is_a?(Hash)
          value
        end

        def string(hash, key, what)
          value = hash[key]
          malformed("#{what} must be a string") unless value.is_a?(String)
          value
        end

        def decimal(text, index)
          malformed("constant #{index} is not a decimal integer string") unless INTEGER_FORMAT.match?(text)
          Integer(text, 10)
        end

        def boolean(value, index)
          malformed("constant #{index} bool value must be true or false") unless [true, false].include?(value)
          value
        end

        # 型名は識別子の形だけを許す。意味(既知の型か)はVerifierが見る。
        def type_symbol(name)
          malformed("type name #{name[0, 40].inspect} is not an identifier") unless name.match?(TYPE_NAME_FORMAT)
          name.to_sym
        end
      end
    end
  end
end
