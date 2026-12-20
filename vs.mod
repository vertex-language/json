name = "json"
version = "1.0.0"
vertex = "0.3"

deps {
    serial = "*"
    indexmap { optional = true }
}

defaultFeatures { "std" }

features {
    std {}
    preserveOrder { "indexmap" }
    rawValue {}
    arbitraryPrecision {}
    unboundedDepth {}
    floatRoundtrip {}
}
