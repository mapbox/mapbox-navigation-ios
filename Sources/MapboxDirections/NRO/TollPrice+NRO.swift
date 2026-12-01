#if canImport(MapboxNavigationNative)
import Foundation
import Turf
internal import _MapboxDirectionsNRO
internal import MapboxNavigationNative

private enum NROKey: String, CodingKey {
    case etc
    case etc2
    case cash
    case small
    case standard
    case middle
    case large
    case jumbo
}

extension TollPrice {
    /// Reproduces `TollPriceCoder.init(from:)`: one price per payment method and vehicle size.
    static func prices(nro cost: NROTollCost, context: NROBuildContext) throws -> [TollPrice] {
        typealias Keys = TollPriceCoder.TollPriceItem.CodingKeys
        let currency = try context.require(cost.currency, Keys.currency)
        let methods = try context.require(cost.paymentMethods, Keys.paymentMethods)
        let foreignMembers = context.foreignMembers(
            cost.unrecognizedProperties,
            excluding: Keys.self
        )

        var amountsByMethod: [(method: String, amounts: [(category: String, amount: Double)])] = []
        if let table = methods.etc {
            amountsByMethod.append((NROKey.etc.stringValue, Self.amounts(of: table)))
        }
        if let table = methods.etc2 {
            amountsByMethod.append((NROKey.etc2.stringValue, Self.amounts(of: table)))
        }
        if let table = methods.cash {
            amountsByMethod.append((NROKey.cash.stringValue, Self.amounts(of: table)))
        }
        // Payment methods and vehicle sizes that the schema does not know stay in the unrecognized properties.
        if methods.hasUnrecognizedProperties,
           let extraMethods = FlexBuffers.jsonObject(methods.unrecognizedProperties)
        {
            for (method, value) in extraMethods.sorted(by: { $0.key < $1.key }) {
                guard case .object(let categories)? = value else { continue }
                var amounts: [(category: String, amount: Double)] = []
                for (category, amount) in categories.sorted(by: { $0.key < $1.key }) {
                    if case .number(let number)? = amount {
                        amounts.append((category, number))
                    }
                }
                amountsByMethod.append((method, amounts))
            }
        }

        var prices: [TollPrice] = []
        for (method, amounts) in amountsByMethod {
            for (category, amount) in amounts {
                var price = TollPrice(
                    currencyCode: currency,
                    paymentMethod: TollPaymentMethod(identifier: method),
                    category: TollCategory(name: category),
                    amount: Self.decimal(amount)
                )
                price.foreignMembers = foreignMembers
                prices.append(price)
            }
        }
        return prices
    }

    private static func amounts(of table: NROCostPerVehicleSize) -> [(category: String, amount: Double)] {
        var amounts: [(category: String, amount: Double)] = []
        if let value = table.small { amounts.append((NROKey.small.stringValue, value)) }
        if let value = table.standard { amounts.append((NROKey.standard.stringValue, value)) }
        if let value = table.middle { amounts.append((NROKey.middle.stringValue, value)) }
        if let value = table.large { amounts.append((NROKey.large.stringValue, value)) }
        if let value = table.jumbo { amounts.append((NROKey.jumbo.stringValue, value)) }
        if table.hasUnrecognizedProperties, let extra = FlexBuffers.jsonObject(table.unrecognizedProperties) {
            for (category, value) in extra.sorted(by: { $0.key < $1.key }) {
                if case .number(let number)? = value {
                    amounts.append((category, number))
                }
            }
        }
        return amounts
    }

    /// `JSONDecoder` reads a number token as a decimal literal; the shortest round-trip description of the
    /// `Double` gives the same literal for prices.
    private static func decimal(_ value: Double) -> Decimal {
        Decimal(string: "\(value)") ?? Decimal(value)
    }
}
#endif
