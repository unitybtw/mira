import SwiftUI

/// `@State` ile aynı işi yapar ama SwiftUI makrosuna ihtiyaç duymaz.
/// Command Line Tools'ta (Xcode olmadan) `@State` makro eklentisi bulunmadığı için gerekli.
/// Xcode kurulduktan sonra istenirse tüm `@ViewState` kullanımları `@State` ile değiştirilebilir.
@propertyWrapper
struct ViewState<Value>: DynamicProperty {
    private let storage: State<Value>

    init(wrappedValue: Value) {
        storage = State(initialValue: wrappedValue)
    }

    var wrappedValue: Value {
        get { storage.wrappedValue }
        nonmutating set { storage.wrappedValue = newValue }
    }

    var projectedValue: Binding<Value> { storage.projectedValue }
}
