import Foundation

/// Arithmetic, percentages, units and money, understood from one line of text.
enum Calculator {
    struct Answer: Equatable { var value: Double, unit = "", text: String }

    /// `rates`: how many of each currency one US dollar buys.
    static func answer(_ raw: String, rates: [String: Double] = [:], home: String = "EUR") -> Answer? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "="))
        guard !s.isEmpty else { return nil }
        if let c = convert(s, rates, home) { return c }
        guard let v = evaluate(s), v.isFinite else { return nil }
        return .init(value: v, text: format(v))
    }
    static func format(_ v: Double, digits: Int = 8) -> String {
        if v != 0, abs(v) >= 1e15 || abs(v) < 1e-7 { return String(format: "%.6g", v) }
        let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = digits; f.usesSignificantDigits = false
        return f.string(from: NSNumber(value: (v * 1e10).rounded() / 1e10 == 0 ? (v == 0 ? 0 : v) : v)) ?? "\(v)"
    }
    static func money(_ v: Double, _ code: String) -> String { let n = abs(v) >= 1 || v == 0 ? 2 : abs(v) >= 0.01 ? 4 : 8; return "\(format(v, digits: n)) \(code)" }

    // MARK: Arithmetic

    static func evaluate(_ s: String) -> Double? {
        var p = Parser(s); guard let v = p.sum(), p.atEnd else { return nil }; return v
    }
    private struct Parser {
        enum Tok: Equatable { case num(Double), op(Character), word(String) }
        var t: [Tok] = [], i = 0, bad = false, deep = 0
        var atEnd: Bool { !bad && i == t.count && !t.isEmpty }
        init(_ raw: String) {
            let c = Array(raw.lowercased()); var k = 0
            while k < c.count {
                let ch = c[k]
                if ch.isWhitespace { k += 1; continue }
                if ch.isASCII && ch.isNumber || ((ch == "." || ch == ",") && k + 1 < c.count && c[k + 1].isNumber) {
                    var n = ""; while k < c.count, c[k].isASCII && c[k].isNumber || c[k] == "." || c[k] == "," || c[k] == "_" { n.append(c[k]); k += 1 }
                    if k + 1 < c.count, c[k] == "e", c[k + 1].isNumber || ((c[k + 1] == "-" || c[k + 1] == "+") && k + 2 < c.count && c[k + 2].isNumber) { n.append("e"); k += 1; n.append(c[k]); k += 1; while k < c.count, c[k].isNumber { n.append(c[k]); k += 1 } }
                    guard let v = Calculator.number(n) else { bad = true; return }; t.append(.num(v)); continue
                }
                if ch.isLetter || ch == "π" || ch == "√" { var w = ""; if ch == "√" { w = "sqrt"; k += 1 } else { while k < c.count, c[k].isLetter || c[k] == "π" { w.append(c[k]); k += 1 } }
                    switch w { case "x", "times": t.append(.op("*")); case "mod": t.append(.op("m")); case "plus": t.append(.op("+")); case "minus": t.append(.op("-")); default: t.append(.word(w)) }; continue }
                switch ch { case "×", "·": t.append(.op("*")); case "÷", ":": t.append(.op("/")); case "−", "–": t.append(.op("-")); case "*" where k + 1 < c.count && c[k + 1] == "*": t.append(.op("^")); k += 1
                case "+", "-", "*", "/", "^", "%", "(", ")", "!": t.append(.op(ch)); default: bad = true; return }
                k += 1
            }
        }
        func peek(_ o: Character) -> Bool { i < t.count && t[i] == .op(o) }
        mutating func sum() -> Double? {
            deep += 1; defer { deep -= 1 }; guard deep < 60, var v = product() else { return nil }
            while peek("+") || peek("-") {
                let minus = peek("-"); i += 1; let from = i; guard let r = product() else { return nil }
                // "200 + 10%" adds ten percent of 200.
                let part = i == from + 2 && peekBack("%") ? v * r : r
                v += minus ? -part : part
            }
            return v
        }
        func peekBack(_ o: Character) -> Bool { i > 0 && t[i - 1] == .op(o) }
        mutating func product() -> Double? {
            guard var v = unary() else { return nil }
            while i < t.count {
                if peek("*") { i += 1; guard let r = unary() else { return nil }; v *= r }
                else if peek("/") { i += 1; guard let r = unary() else { return nil }; v /= r }
                else if peek("m") { i += 1; guard let r = unary() else { return nil }; v = v.truncatingRemainder(dividingBy: r) }
                else if t[i] == .word("of") { i += 1; guard let r = unary() else { return nil }; v *= r }
                else if peek("(") || { if case .word = t[i] { true } else { false } }() { guard let r = unary() else { return nil }; v *= r } // 2(3+1), 2 pi
                else { break }
            }
            return v
        }
        mutating func unary() -> Double? {
            deep += 1; defer { deep -= 1 }; guard deep < 60 else { return nil }
            if peek("-") { i += 1; return unary().map { -$0 } }; if peek("+") { i += 1; return unary() }
            guard var v = atom() else { return nil }
            while peek("%") || peek("!") {
                if peek("%") { v /= 100 } else { guard v >= 0, v <= 170, v == v.rounded() else { return nil }; v = v < 2 ? 1 : (2...Int(v)).reduce(1.0) { $0 * Double($1) } }
                i += 1 }
            if peek("^") { i += 1; guard let e = unary() else { return nil }; v = pow(v, e) }
            return v
        }
        mutating func atom() -> Double? {
            guard i < t.count else { return nil }
            switch t[i] {
            case .num(let v): i += 1; return v
            case .op("("): i += 1; guard let v = sum() else { return nil }; if peek(")") { i += 1 } else if i < t.count { return nil }; return v // a missing last bracket is fine
            case .word(let w):
                i += 1
                switch w { case "pi", "π": return .pi; case "e": return M_E; default: break }
                let f: ((Double) -> Double)? = switch w { case "sqrt": { $0.squareRoot() }; case "sin": { sin($0 * .pi / 180) }; case "cos": { cos($0 * .pi / 180) }; case "tan": { tan($0 * .pi / 180) }; case "ln": { log($0) }; case "log": { log10($0) }; case "abs": { abs($0) }; case "round": { $0.rounded() }; case "floor": { floor($0) }; case "ceil": { ceil($0) }; default: nil }
                guard let f, let v = atom() else { return nil }; return f(v)
            default: return nil }
        }
    }
    /// "1,234.5", "1.234,5" and "3,5" all mean what they look like.
    static func number(_ s: String) -> Double? {
        guard s.range(of: "[.,][.,]", options: .regularExpression) == nil else { return nil }
        var s = s.replacingOccurrences(of: "_", with: "")
        let dots = s.filter { $0 == "." }.count, commas = s.filter { $0 == "," }.count
        if commas > 0, dots > 0 { if s.lastIndex(of: ",")! > s.lastIndex(of: ".")! { s = s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") } else { s = s.replacingOccurrences(of: ",", with: "") } }
        else if commas == 1 { let after = s.split(separator: ",", omittingEmptySubsequences: false).last!.count; s = s.replacingOccurrences(of: ",", with: after == 3 && !s.hasPrefix("0") && !s.hasPrefix(",") ? "" : ".") }
        else if commas > 1 { s = s.replacingOccurrences(of: ",", with: "") } else if dots > 1 { s = s.replacingOccurrences(of: ".", with: "") }
        return Double(s)
    }

    // MARK: Units and money

    private static let signs: [Character: String] = ["$": "usd", "€": "eur", "£": "gbp", "¥": "jpy", "₾": "gel", "₽": "rub", "₹": "inr", "₺": "try", "₴": "uah", "₿": "btc", "₩": "krw"]
    private static let words = ["dollar": "USD", "dollars": "USD", "euro": "EUR", "euros": "EUR", "pound sterling": "GBP", "lari": "GEL", "gel": "GEL", "yen": "JPY", "rubles": "RUB", "rouble": "RUB", "lira": "TRY", "rupees": "INR", "bitcoin": "BTC", "bitcoins": "BTC", "francs": "CHF", "yuan": "CNY", "zloty": "PLN"]
    private static let units: [String: Dimension] = {
        var u: [String: Dimension] = [:]
        func add(_ d: Dimension, _ n: String) { n.split(separator: ",").forEach { u[String($0)] = d } }
        add(UnitLength.millimeters, "mm,millimeter,millimeters"); add(UnitLength.centimeters, "cm,centimeter,centimeters"); add(UnitLength.meters, "m,meter,meters,metre,metres"); add(UnitLength.kilometers, "km,kilometer,kilometers,kilometre,kilometres")
        add(UnitLength.inches, "inch,inches,\""); add(UnitLength.feet, "ft,foot,feet,'"); add(UnitLength.yards, "yd,yard,yards"); add(UnitLength.miles, "mi,mile,miles"); add(UnitLength.nauticalMiles, "nmi")
        add(UnitMass.milligrams, "mg"); add(UnitMass.grams, "g,gram,grams"); add(UnitMass.kilograms, "kg,kgs,kilo,kilos,kilogram,kilograms"); add(UnitMass.metricTons, "t,ton,tons,tonne,tonnes"); add(UnitMass.ounces, "oz,ounce,ounces"); add(UnitMass.pounds, "lb,lbs,pound,pounds"); add(UnitMass.stones, "st,stone")
        add(UnitTemperature.celsius, "c,°c,celsius"); add(UnitTemperature.fahrenheit, "f,°f,fahrenheit"); add(UnitTemperature.kelvin, "k,kelvin")
        add(UnitVolume.milliliters, "ml"); add(UnitVolume.liters, "l,liter,liters,litre,litres"); add(UnitVolume.gallons, "gal,gallon,gallons"); add(UnitVolume.cups, "cup,cups"); add(UnitVolume.tablespoons, "tbsp"); add(UnitVolume.teaspoons, "tsp"); add(UnitVolume.fluidOunces, "floz"); add(UnitVolume.pints, "pint,pints"); add(UnitVolume.quarts, "quart,quarts")
        add(UnitSpeed.kilometersPerHour, "km/h,kmh,kph"); add(UnitSpeed.milesPerHour, "mph"); add(UnitSpeed.metersPerSecond, "m/s"); add(UnitSpeed.knots, "knot,knots,kn")
        add(UnitArea.squareMeters, "m2,m²,sqm"); add(UnitArea.squareKilometers, "km2,km²"); add(UnitArea.squareFeet, "ft2,ft²,sqft"); add(UnitArea.acres, "acre,acres"); add(UnitArea.hectares, "ha,hectare,hectares")
        add(UnitDuration.seconds, "s,sec,second,seconds"); add(UnitDuration.minutes, "min,mins,minute,minutes"); add(UnitDuration.hours, "h,hr,hrs,hour,hours"); add(UnitDuration(symbol: "days", converter: UnitConverterLinear(coefficient: 86400)), "d,day,days"); add(UnitDuration(symbol: "weeks", converter: UnitConverterLinear(coefficient: 604800)), "week,weeks")
        add(UnitInformationStorage.bits, "bit,bits"); add(UnitInformationStorage.bytes, "b,byte,bytes"); add(UnitInformationStorage.kilobytes, "kb"); add(UnitInformationStorage.megabytes, "mb"); add(UnitInformationStorage.gigabytes, "gb"); add(UnitInformationStorage.terabytes, "tb")
        add(UnitInformationStorage.kibibytes, "kib"); add(UnitInformationStorage.mebibytes, "mib"); add(UnitInformationStorage.gibibytes, "gib"); add(UnitInformationStorage.tebibytes, "tib")
        add(UnitEnergy.joules, "j,joule,joules"); add(UnitEnergy.kilojoules, "kj"); add(UnitEnergy.kilocalories, "kcal,cal,calories"); add(UnitEnergy.kilowattHours, "kwh"); add(UnitPressure.bars, "bar"); add(UnitPressure.poundsForcePerSquareInch, "psi"); add(UnitPressure.hectopascals, "hpa"); add(UnitAngle.degrees, "deg,degrees"); add(UnitAngle.radians, "rad")
        return u
    }()
    private static let join = try! NSRegularExpression(pattern: #"^(.*?[\d.)%])\s*([^\d\s()+*^%][^\d()+*^%]*?|m2|km2|ft2)\s*(?:\b(?:in|to|as|into)\b|->|→|=)\s*(\S.*?)$"#, options: .caseInsensitive)
    private static let single = try! NSRegularExpression(pattern: #"^(.*?[\d.)%])\s*([a-z]{3,8})$"#, options: .caseInsensitive)

    private static func code(_ s: String, _ rates: [String: Double]) -> String? { let l = s.lowercased(); if let w = words[l] { return w }; let u = s.uppercased(); return rates[u] != nil || u == "USD" ? u : nil }
    private static func convert(_ raw: String, _ rates: [String: Double], _ home: String) -> Answer? {
        var s = raw
        for (sign, c) in signs { // "$20" and "20$" both become "20 usd"
            if s.first == sign { s.removeFirst(); if let end = s.firstIndex(where: { !($0.isNumber || $0 == "." || $0 == "," || $0 == " ") }) { s.insert(contentsOf: " \(c) ", at: end) } else { s += " \(c)" } }
            else { s = s.replacingOccurrences(of: String(sign), with: " \(c) ") }
        }
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        let ns = s as NSString, all = NSRange(location: 0, length: ns.length)
        func money(_ v: Double, _ a: String, _ b: String) -> Answer? { convert(v, a, b, rates).map { .init(value: $0, unit: b, text: Self.money($0, b)) } }
        if let m = join.firstMatch(in: s, range: all) {
            let from = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces), to = ns.substring(with: m.range(at: 3)).trimmingCharacters(in: .whitespaces)
            guard let v = evaluate(ns.substring(with: m.range(at: 1))) else { return nil }
            if let a = units[from.lowercased()], let b = units[to.lowercased()], type(of: a) == type(of: b) {
                let r = Measurement(value: v, unit: a).converted(to: b).value; return .init(value: r, unit: to, text: "\(format(r, digits: abs(r) >= 1 ? 4 : 8)) \(b.symbol)")
            }
            if let a = code(from, rates), let b = code(to, rates) { return money(v, a, b) }
            return nil
        }
        if !rates.isEmpty, let m = single.firstMatch(in: s, range: all), let a = code(ns.substring(with: m.range(at: 2)), rates), let v = evaluate(ns.substring(with: m.range(at: 1))) {
            return money(v, a, a == home ? "USD" : home) }
        return nil
    }
    static func convert(_ v: Double, _ a: String, _ b: String, _ rates: [String: Double]) -> Double? {
        guard let x = a == "USD" ? 1 : rates[a], let y = b == "USD" ? 1 : rates[b], x > 0 else { return nil }; return v / x * y
    }
}
