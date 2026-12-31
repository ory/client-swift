extension String {

    /// The string with the decimal digits of every script, such as `٣` or `３`, as `0` to `9`.
    ///
    /// Every other character stays as it is, also other numbers, such as `²` or `四`.
    var withASCIIDigits: String {
        String(String.UnicodeScalarView(unicodeScalars.map { scalar in
            guard scalar.properties.numericType == .decimal, let value = scalar.properties.numericValue else {
                return scalar
            }
            return Unicode.Scalar(UInt8(ascii: "0") + UInt8(value))
        }))
    }
}
