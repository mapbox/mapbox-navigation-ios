import CarPlay

@_spi(CarPlaySearchInternal)
public protocol CarPlaySearchControllerInternalDelegate {
    func selectSuggestion(item: CPSelectableListItem, completion: @escaping () -> Void)
}
