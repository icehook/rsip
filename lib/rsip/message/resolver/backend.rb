module RSIP
  module Message
    module Resolver
      class Backend
        def lookup_naptr(_domain)
          []
        end

        def lookup_srv(_name)
          []
        end

        def lookup_a(_name)
          []
        end

        def lookup_aaaa(_name)
          []
        end
      end
    end
  end
end
