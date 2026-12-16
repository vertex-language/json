module json
version 1.0.0
vertex 0.2

feature std default
feature preserveOrder = indexmap
feature rawValue
feature arbitraryPrecision
feature unboundedDepth
feature floatRoundtrip

require serial git https://github.com/vertex-language/serial
require indexmap git https://github.com/vertex-language/indexmap optional
