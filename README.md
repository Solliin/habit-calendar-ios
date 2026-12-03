# HabitCalendar (Привычки) v1.3.0

Минималистичный iOS-трекер привычек в стиле **Warm Liquid Glass** (iOS 26/27 × «Тёплый мягкий минимализм») на **SwiftUI**, **Observation (`@Observable`)**, **SwiftData** и **StoreKit 2** (`iOS 17.0+`).

## Возможности v1.3.0
- **Подписка HabitCalendar Pro:** модель Freemium (до 4 активных привычек бесплатно), StoreKit 2 и контекстный `PaywallView` (плюс переключатель режима Free/Pro для локального тестирования).
- **Круги друзей и сторис:** полоска «Друзья сегодня» вверху главного экрана, шторка друга с отправкой поддержки (`👏 Поддержать`), создание/вход в круги по коду (`HC-XXXX`) и deep link `habitcalendar://join/...`.
- **ИИ-аналитика:** расчёт парных корреляций между привычками, прогноз слабых дней и риска срыва, индекс ритма и «✨ ИИ-разбор недели» с облачным прокси и оффлайн-движком.
- **Типы целей и расписание:** бинарные привычки и счётчики (с выбором любого дня, быстрыми пресетами и точным вводом числа), ежедневный график, дни недели или N раз в неделю.
- **Жесты и навигация:** парящая стеклянная нижняя панель (Floating Liquid Glass Tab Bar) с 3 вкладками (**Привычки / Статистика / Настройки**), горизонтальный свайп для переключения месяцев, свайп-в-архив с Undo и компактный режим списка.
- **Оформление:** Warm Cream Light, Warm Graphite Dark, адаптация под Dynamic Type и минималистичная иконка (`scripts/ensure_app_icon.py`).

## Архитектура
Clean MVVM + feature-first структура:
- `Sources/App` — DI-контейнер `AppContainer`, `AppRouter`, `MainTabView` с Floating Liquid Glass Tab Bar.
- `Sources/Domain` — чистые модели (`DayKey`, `Habit`, `ProEntitlement`, `SocialCircleModels`, `AIInsightModels`), калькуляторы серий, статистики и `AIAnalyticsPayloadBuilder`.
- `Sources/Data` — SwiftData-схема, `SwiftDataHabitRepository`, `LocalSocialCircleRepository`, `HybridAIInsightsService`, `JSONBackupService`.
- `Sources/Core` — дизайн-система (`HabitPalette`, `LiquidGlassModifiers`), `StoreKitSubscriptionManager`, компоненты, хаптики и уведомления.
- `Sources/Features` — `HabitsList`, `HabitDetail`, `HabitEditor`, `Stats`, `Social`, `Paywall`, `Settings`.
- `Tests/` — 20 юнит-тест-сьютов (Domain, Data, Core, App, Features).
