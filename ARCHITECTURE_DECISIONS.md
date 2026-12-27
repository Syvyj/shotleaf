# ARCHITECTURE_DECISIONS.md — Shotleaf

Журнал архітектурних рішень (ADR) для Shotleaf — нативного macOS AI Productivity Suite.
Кожен запис: **що вирішили**, **чому**, **які альтернативи розглядали**.

> Статуси: ✅ ПРИЙНЯТО · 🟡 ЗАПРОПОНОВАНО · ⏳ ОЧІКУЄ ПІДТВЕРДЖЕННЯ · ❌ ВІДХИЛЕНО · ⛔ СКАСОВАНО

> **Поточний стан (2026-11-19).** Shotleaf: скріншоти з редактором, довгі скріншоти, текст з екрана (Vision), історія буфера й сніпети. ШІ-панель і провайдери прибрано (ADR-0067), дописування тексту з моделлю — теж (ADR-0071); сторонніх бібліотек не лишилося. Код відкритий під GPL-3.0, збірки на GitHub Releases без Developer ID (ADR-0069). Записи до ADR-0067 про ШІ-панель — історичні. Дорожня карта ведеться окремо, поза репозиторієм.

---

## Контекст продукту

Один нативний macOS-застосунок, що об'єднує глобальний хоткей і floating UI поверх будь-якої програми, швидкі скріншоти з OCR і анотаціями, та inline-дописування локальною моделлю. Одне ядро, один UI, модульна архітектура.

Принципи: SwiftUI · сучасні Apple API · local-first · privacy-first · keyboard-first · plugin-friendly · модульність · мінімум сторонніх залежностей.

---

## ADR-0001 — Модульність через локальні SPM-пакети 🟡
**Рішення.** Кожен модуль (Core, AIKit, ContextKit, CaptureKit, OCRKit, AppUI, SettingsKit) — окремий локальний Swift Package. Тонкий таргет `App` як Composition Root.
**Чому.** Компілятор фізично забороняє доступ до неоголошених залежностей → межі модулів неможливо порушити випадково. Тестопридатність, паралельна збірка, чистий граф залежностей.
**Альтернативи.** Папки в одному таргеті (межі лише за домовленістю, легко порушити). Окремі `.framework` (важчий білд, зайва церемонія).

## ADR-0002 — Фічеві модулі не залежать один від одного 🟡
**Рішення.** Усі фічеві модулі залежать лише від `Core` (контракти). Звʼязує їх тільки шар `App`.
**Чому.** Основа plugin-friendly: нова реалізація протоколу не вимагає правок у сусідніх модулях. Низька звʼязність.
**Альтернативи.** Прямі залежності між модулями (швидше пишеться, але перетворюється на моноліт).

## ADR-0003 — Protocol-oriented + Dependency Injection 🟡
**Рішення.** Усе зовнішнє (AI, контекст, захоплення, OCR, хоткеї) — за протоколами в `Core`. Конкретні реалізації створюються лише в `AppContainer`.
**Чому.** Заміна реалізацій, мокання в тестах, єдине місце композиції.
**Альтернативи.** Синглтони/прямі виклики (швидко, але жорстко звʼязано, погано тестується).

## ADR-0004 — Swift Concurrency + Observation 🟡
**Рішення.** async/await та actors замість колбеків; стрімінг AI через `AsyncStream`. Стан UI — через `@Observable` (Observation framework).
**Чому.** Сучасні Apple API, менше бойлерплейту за Combine, безпека потоків через actors.
**Альтернативи.** Combine (важче, більше церемонії), GCD-колбеки (застаріло).
**Наслідок.** Мінімальна версія macOS 14+ (через `@Observable`). Див. ADR-0011.

## ADR-0005 — Єдиний протокол `AIProvider` + Registry + Capabilities 🟡
**Рішення.** Усі провайдери (Embedded, LM Studio, Ollama, OpenAI-compatible) реалізують `AIProvider`. `AIProviderRegistry` маршрутизує. Кожен провайдер оголошує `ProviderCapabilities` (supportsVision/Audio, maxContextTokens).
**Чому.** Незалежність від одного вендора (вимога), легке додавання провайдерів, адаптація запиту під можливості.
**Альтернативи.** Окремий API на провайдера (не масштабується).

## ADR-0006 — Embedded-движок: MLX Swift, модель Gemma 4 E2B 🟡
**Рішення.** Локальна модель у процесі застосунку через MLX Swift; дефолт — Gemma 4 E2B (мультимодальна, ~2.3B effective, <1.5GB, 128K контекст). Конкретний движок схований за абстракцією `EmbeddedEngine`.
**Чому.** Виконує вимогу «без LM Studio/Ollama/llama.cpp». Нативний для Apple Silicon, ~10-30% швидший за GGUF, multimodal (text+vision+audio).
**Ризик.** Відомі пробіли в лоадерах Gemma 4 у `mlx-swift-lm` (issue #282) → потрібна абстракція, щоб тимчасово підмінити реалізацію.
**Альтернативи.** llama.cpp/GGUF (підтримка Intel, але C++-міст і трохи повільніше). Рішення залежить від цільового заліза — див. ADR-0012.

## ADR-0007 — Мультимодальний `AIRequest` (`[ContentPart]`) з першого дня 🟡
**Рішення.** Запит складається з частин (`.text`, `.image`, `.audio`), а не з рядка. `PromptBuilder` адаптує під capabilities: vision-провайдеру — зображення напряму; текстовому — спершу OCR → текст.
**Чому.** Gemma 4 E2B бачить зображення; подавати скріншот напряму краще за OCR. OCR лишається доповненням (текстові провайдери, функція «copy text from image»).
**Альтернативи.** Текст-онлі запит (втрата ключової переваги моделі, переробка пізніше).

## ADR-0008 — Floating UI через non-activating NSPanel 🟡
**Рішення.** Плаваюча панель — `NSPanel` (non-activating) з SwiftUI-вмістом через хостинг-міст.
**Чому.** Має зʼявлятися поверх будь-якого застосунку, не крадучи фокус (інакше губиться виділення в активній програмі).
**Альтернативи.** Звичайне SwiftUI Window (краде фокус — не годиться).

## ADR-0009 — Меню-бар через MenuBarExtra 🟡
**Рішення.** `MenuBarExtra` (SwiftUI, macOS 13+).
**Чому.** Сучасний нативний API, мінімум коду.
**Альтернативи.** `NSStatusItem` вручну (більше коду, потрібно лише за нестандартного UX).

## ADR-0010 — Виділений текст: Accessibility з fallback на ⌘C 🟡
**Рішення.** Спершу читаємо виділення через AXUIElement; якщо застосунок не віддає — fallback на симуляцію ⌘C з відновленням буфера.
**Чому.** AX чистіший і не псує буфер; fallback покриває застосунки без AX.
**Альтернативи.** Лише clipboard (псує буфер, менше контексту), лише AX (не всюди працює).

## ADR-0011 — Захоплення екрана: ScreenCaptureKit; OCR: Vision 🟡
**Рішення.** Скріншоти через ScreenCaptureKit; розпізнавання тексту on-device через Vision.
**Чому.** Сучасні API, privacy-first (нічого не йде в мережу), якісний OCR з коробки.
**Альтернативи.** `CGWindowListCreateImage` (застаріло), сторонні OCR (зайва залежність, гірша приватність).

---

## ADR-0012 — Цільове залізо: лише Apple Silicon ✅
**Рішення.** Підтримуємо лише Apple Silicon (M1+). Intel не підтримуємо.
**Чому.** Дозволяє MLX Swift як основний embedded-движок без компромісів (нативно, швидко, мультимодально); узгоджується з local-first і простотою кодової бази.
**Альтернативи.** +Intel (ширша аудиторія, але embedded довелося б робити на llama.cpp/GGUF — C++-міст, повільніше, без переваг MLX).
**Оновлення 2026-11-20.** Після ADR-0071 MLX немає, тож причина вище відпала: застосунок лише на фреймворках Apple і технічно збирається як universal. Лишаємось arm64-only, доки Intel ніхто не попросить: на Intel його не тестували, а universal-збірка — це `ARCHS` у `scripts/make-release.sh` і CI плюс перевірка на Intel Mac.
**Наслідок.** Підтверджує MLX у ADR-0006.

## ADR-0013 — Розповсюдження: Developer ID, поза App Store (Developer ID відкладено, див. ADR-0069)
**Рішення.** Developer ID + нотаризація + hardened runtime; App Sandbox вимкнено.
**Чому.** Accessibility + глобальні хоткеї + screen recording несумісні з повним App Sandbox Mac App Store. Цей шлях дає повний доступ без обрізання ключових функцій.
**Альтернативи.** Mac App Store (ширша дистрибуція, але конфлікт із ключовими функціями), обидва шляхи (дві конфігурації прав — зайве на старті).

## ADR-0014 — Мінімальна версія macOS: 15 (Sequoia) ✅
**Рішення.** Мінімум macOS 15 (Sequoia).
**Чому.** Найновіші API, найменше обхідних шляхів, `@Observable`/ScreenCaptureKit/Vision «з коробки», найчистіший код для нового комерційного продукту.
**Альтернативи.** macOS 14 (трохи ширша аудиторія), macOS 13 (найширша, але без `@Observable`, довелося б Combine/ObservableObject).

---

# Уточнення після рев'ю (Architecture Review Final) ✅

## ADR-0015 — Один Package.swift з багатьма таргетами (уточнює ADR-0001) ✅
**Рішення.** Замість N окремих SPM-пакетів — один `Package.swift` із багатьма таргетами (Core + 7 модулів + executable + тести).
**Чому.** Компілятор однаково забороняє таргету доступ до неоголошених залежностей — гарантія меж та сама, що й у ADR-0001, але без церемонії N пакетів. Окремі пакети потрібні лише для незалежного версіонування/релізу, чого в нас нема.
**Альтернативи.** N окремих пакетів із local path-залежностями (більше ceremony, без додаткової ізоляції). Залишаємо можливість виділити пакет згодом.

## ADR-0016 — ActionKit як окремий модуль ✅
**Рішення.** Усі користувацькі дії (Rewrite, Explain, Translate, Summarize, Reply, Extract, майбутні) — у модулі ActionKit. InferenceKit не знає, що таке «Rewrite»; він отримує готовий `AIRequest`.
**Чому.** Дії розширюються незалежно від AI; додавання дії = новий тип, без змін деінде. Чистий поділ policy (дія) і механізму (виконання).
**Альтернативи.** Логіка дій усередині AI-шару (змішує відповідальності, заважає масштабуванню).

## ADR-0017 — Action-керований PromptBuilder (не God Object) ✅
**Рішення.** Потік `ContextSnapshot → Action → PromptBuilder → AIRequest → Provider`. Action декларує `ContextRequirements` і володіє `PromptTemplate`; PromptBuilder лише підставляє дані й вирішує image-vs-OCR за `ProviderCapabilities`. OCR/збір контексту/стрімінг робить `ActionRunner`.
**Чому.** PromptBuilder лишається маленьким асемблером; знання про сенс дії — в Action. Тестопридатно, без God Object.
**Альтернативи.** PromptBuilder, що знає всі дії (перетворюється на God Object).

## ADR-0018 — OCRKit → PerceptionKit (уточнює ADR-0011) ✅
**Рішення.** Модуль називається **PerceptionKit**, а не VisionKit.
**Чому.** Користувач слушно зауважив, що Vision-фреймворк ширший за OCR (OCR, object detection, barcode, image analysis). Але **`VisionKit` — це наявний фреймворк Apple** (DataScanner, document camera) → колізія імен, як колись `UIKit`. `PerceptionKit` (машинне сприйняття) вільний і семантично точний.
**Альтернативи.** VisionKit (колізія), VisualKit/SightKit (вільні, але менш точні семантично).

## ADR-0019 — AIKit → InferenceKit (уточнює ADR-0005) ✅
**Рішення.** Модуль називається **InferenceKit**.
**Чому.** Відповідатиме не лише за LLM: embeddings, reranking, vision-моделі, Whisper, TTS, local runtime — усе це inference. Назва точніша для довгострокової підтримки.
**Альтернативи.** AIKit (зрозуміло, але вужче за реальний обсяг модуля).

## ADR-0020 — ContextSnapshot: immutable + Sendable ✅
**Рішення.** `struct ContextSnapshot: Sendable` без mutable state; збагачення (напр. OCR) повертає копію (`withRecognizedScreenText`).
**Чому.** Знімок контексту має бути незмінним фактом; безпечно передається між акторами/тасками.
**Альтернативи.** Mutable-модель (гонки, складніша логіка).

## ADR-0021 — Core лишається Foundation-only (governance) ✅
**Рішення.** Core імпортує лише Foundation: жодного AppKit/SwiftUI/MLX/Vision/ScreenCaptureKit. Зображення/аудіо в домені — як байти + метадані (`ImagePayload`/`AudioPayload`), а не платформні типи.
**Принцип.** Нова можливість = новий модуль. Якщо для фічі треба міняти Core або переписувати наявні модулі — спершу пропонуємо рефакторинг архітектури з обґрунтуванням.
**Альтернативи.** Дозволити платформні типи в Core (зручніше зараз, але протікання залежностей і втрата чистоти контрактів).

## ADR-0022 — Тести на Swift Testing ✅
**Оновлення (2026-10-07).** Повний Xcode тепер є — `swift test --package-path ShotleafKit` виконується локально; примітка про CLT нижче застаріла.
**Рішення.** Юніт-тести на Swift Testing (`import Testing`), не XCTest.
**Чому.** Сучасний фреймворк, кращий синтаксис. Примітка: у headless CLI-toolchain (без повного Xcode) ні XCTest, ні Testing недоступні — `swift test` виконується в Xcode/CI; критерій етапу 1 — зелений `swift build`.
**Альтернативи.** XCTest (старіший; теж недоступний у цьому середовищі).

---

# Етап B — InferenceKit ✅

## ADR-0023 — Один OpenAICompatibleProvider для всіх вендорів ✅
**Рішення.** Єдина реалізація `OpenAICompatibleProvider` обслуговує OpenAI, OpenRouter, LM Studio, Ollama та будь-який OpenAI-сумісний API. Відмінності — лише в `OpenAIConfiguration` (baseURL / apiKey / headers / capabilities), не в логіці.
**Чому.** Нуль дублювання запиту/стрімінгу/обробки помилок. LM Studio Adapter і пресети (OpenAI/OpenRouter/Ollama) — тонкі фабрики поверх одного провайдера.
**Альтернативи.** Окремий клас на вендора (дублювання, розходження поведінки).

## ADR-0024 — Модель у конфізі провайдера, змінна через Mutex ✅
**Рішення.** Обрана модель живе в `OpenAIConfiguration.model`; провайдер тримає конфіг у `Mutex` (Swift `Synchronization`) і дозволяє `selectModel`/`reconfigure` у рантаймі без перестворення. `availableModels()` тягне список з `/models`.
**Чому.** «Вибір моделі» без зміни AIRequest; AIRequest лишається провайдер-агностичним. Потокобезпечно без актора (щоб `stream` лишався синхронним для виклику).
**Альтернативи.** Модель в AIRequest (протікання провайдер-специфіки в домен); провайдер-актор (зробив би `stream` async-викликом).

## ADR-0025 — Стрімінг через AsyncThrowingStream + кооперативне скасування ✅
**Рішення.** `stream(_:) -> AsyncThrowingStream<TokenChunk, Error>` поверх `URLSession.bytes` з парсингом SSE; `onTermination` скасовує `Task`, який скасовує мережевий запит. Скасування → `InferenceError.cancelled`.
**Чому.** Нативний backpressure, природне завершення (`finish`), скасування «з коробки» при виході зі споживчого циклу.
**Альтернативи.** Колбеки/Combine (більше церемонії, гірше скасування).

## ADR-0026 — Типізовані помилки `InferenceError` ✅
**Рішення.** Усі network/HTTP/API/decoding/timeout/cancel мапляться в `InferenceError`. Тіло помилки OpenAI (`{error:{message,type,code}}`) парситься; інакше — `.http(status, body)`. Timeout через `URLRequest.timeoutInterval`/конфіг сесії.
**Чому.** Стабільний типізований контракт для UI та ретраїв замість сирих `URLError`.

## ADR-0027 — Health check як неблокуючий статус ✅
**Рішення.** `healthCheck() async -> ProviderHealth` (не кидає; `.healthy`/`.unhealthy(reason)`), реалізований через легкий `availableModels()`.
**Чому.** UI може опитувати провайдери (особливо локальні LM Studio/Ollama) без обробки винятків.

## ADR-0028 — Кілька активних провайдерів на рівні Registry ✅
**Рішення.** `InferenceProviderRegistry` (actor) тримає N провайдерів одночасно (Embedded/LM Studio/OpenAI/OpenRouter), зберігає порядок, перемикання — `setCurrent(id:)`; інтроспекція — `registeredIDs`/`allProviders`/`current`.
**Чому.** Перемикання моделей/бекендів — операція реєстру, а не перестворення графа. ActionRunner бере `currentProvider()` через `InferenceProviderResolving`.

## ADR-0029 — MockStreamingProvider + inference-demo для перевірки без мережі ✅
**Рішення.** `MockStreamingProvider` стрімить канонічну відповідь по токенах (з підтримкою cancel); executable `inference-demo` проганяє повний шлях Action → PromptBuilder → AIRequest → Provider → streaming → completion + cancel + switch.
**Чому.** Перевірка архітектури в headless-середовищі без сервера/мережі; та сама заглушка слугує тестам.
**Перевірено:** `swift build` ✓, `swift run inference-demo` ✓ (стрімінг, finish_reason, скасування, перемикання).

---

# Уточнення перед закриттям InferenceKit ✅

## ADR-0030 — Action → Executor (AI — лише один із виконавців) ✅
**Рішення.** `Action` більше не будує `AIRequest`. Він повертає `ActionPlan` (`ExecutorID` + `any ActionCommand`). `ActionExecutor` (Core) виконує команду й повертає `AsyncThrowingStream<ActionOutput, Error>`. Інференс — це `InferenceExecutor` (InferenceKit), поряд з `ClipboardExecutor` тощо. `ExecutorID` і `ActionCommand` — відкриті для розширення (нові виконавці/команди без зміни Core).
**Чому.** Rewrite/Translate і Screenshot/Copy/OCR/Open URL уніфіковані під одним потоком Action→Executor; нові дії не торкаються архітектури. `ActionRunner` диспетчеризує по `ExecutorID`, виконавці інжектяться Composition Root.
**Альтернативи.** Action, прив'язаний до інференсу (поточний стан — не масштабується на не-AI дії); закритий enum команд (заважав би плагінам).
**Перевірено.** Demo: `Rewrite`→inference, `Copy`→clipboard через той самий runner.

## ADR-0031 — Provider → Runtime → Model ✅
**Рішення.** Розділено три поняття: `InferenceProvider` (бекенд), `RuntimeInfo` (рушій: MLX / llama.cpp / anthropic), `ModelInfo`/`ModelRef` (модель). `ModelRef { providerID, runtimeID?, modelID }`. Конфіг провайдера отримав `runtimeID`; OpenRouter витягує runtime з префікса моделі.
**Чому.** LM Studio = один провайдер з кількома runtime; OpenRouter маршрутизує до upstream-рушія; Embedded=MLX. Спрощує майбутню підтримку багатьох моделей/рушіїв.
**Альтернативи.** Плаский `model: String` (змішує поняття, ускладнює UI вибору моделі/рушія).

## ADR-0032 — Внутрішній Event Bus ✅
**Рішення.** `EventBus` (Core, fan-out, кілька підписників через `Mutex` + `AsyncStream`) + `AppEvent` (HotkeyPressed, ActionStarted/Finished, InferenceStarted/Finished, ScreenshotTaken, OCRFinished, ProviderChanged, PermissionGranted, `.custom`). Підключено до `ActionRunner`, `InferenceExecutor`, `InferenceProviderRegistry`.
**Чому.** Фундамент для Debug / Plugins / Automation / Macros / Statistics — закладено зараз, поки база мала. НЕ для аналітики/логування.
**Альтернативи.** NotificationCenter (нетипізовано, не Sendable-first), Combine (важче). `.custom` лишає простір плагінам без зміни enum.

---

## СТАТУС: InferenceKit ЗАКРИТО ✅
Не полірується далі. Наступна ітерація — **App Shell** (Menu Bar, Global Hotkey, NSPanel non-activating, Permission Manager, Settings). Далі: ContextKit → CaptureKit → PerceptionKit → реальні Actions. Без функціональності «про запас».

---

# Етап App Shell ✅

## ADR-0033 — .xcodeproj + локальний SPM-пакет у підтеці (не workspace) ✅
**Рішення.** Один `Shotleaf.xcodeproj` (app-таргет у корені, App/) лінкує локальний SPM-пакет із підтеки `ShotleafKit/` через `XCLocalSwiftPackageReference` (relativePath "ShotleafKit"). Без `.xcworkspace`.
**Уточнення (first-run).** Спочатку пакет був у корені (relativePath ".") поряд із .xcodeproj — це відомий проблемний кейс для Xcode (пакет у теці проєкту). Перенесено у `ShotleafKit/` — стандартний надійний layout «app + local package». Білд пакета: `swift build --package-path ShotleafKit` (через `DEVELOPER_DIR=/Library/Developer/CommandLineTools`).
**Чому.** Потрібен підписаний `.app`-бандл зі стабільним bundle ID для TCC-дозволів (Accessibility/Screen Recording/Input Monitoring); SPM-executable цього не дає. Модулі лишаються SPM-таргетами → межі (ADR-0015) збережено, `swift build` працює.
**Альтернативи.** SPM + скрипт .app + ad-hoc підпис (дев-дружньо, але не те, що обрав користувач); повністю нативний .xcodeproj з framework-таргетами (втрата `swift build`/CLI-demo).
**Застереження.** Повного Xcode в дев-середовищі немає (`xcodebuild` блокується ліцензією) → pbxproj згенеровано вручну за стандартною схемою і провалідовано `plutil -lint`; фінальна збірка/підпис — у Xcode користувача (прийняти ліцензію: `sudo xcodebuild -license accept`, виставити Team).

## ADR-0034 — Логіка App Shell у бібліотеці AppFeature ✅
**Рішення.** Уся логіка (AppContainer, AppCoordinator, PermissionManager, hotkey, NSPanel, menu/settings views) — у SPM-бібліотеці `AppFeature`. У `.xcodeproj` лишається тільки `@main App` (App/ShotleafApp.swift).
**Чому.** `swift build` верифікує App Shell headless; xcodeproj додає лише signable shell. App-таргет залежить лише від продукту `AppFeature` (мінімальний pbxproj).
**Альтернативи.** Уся логіка в app-таргеті xcodeproj (не компілюється headless, не тестується через SPM).

## ADR-0035 — Глобальний хоткей через Carbon RegisterEventHotKey ✅
**Оновлення.** Дефолт — ⌘⇧Space (див. ADR-0040). `start()` повертає `Bool`: якщо хоткей зайнятий іншою програмою, це видно в меню.
**Рішення.** `GlobalHotkeyService` на Carbon (`RegisterEventHotKey` + `InstallEventHandler`), дефолт ⌥-Space, події в `HotkeyService.events` (AsyncStream). C-callback без захоплень + userData→self.
**Чому.** Стандартний, без сторонніх залежностей спосіб системного хоткея на macOS. Сучасних чисто-Swift API для глобальних хоткеїв немає.
**Альтернативи.** CGEventTap (важче, потребує Input Monitoring завжди), сторонні бібліотеки (проти принципу мінімум залежностей).

## ADR-0036 — Floating UI: non-activating NSPanel ✅
**Рішення.** `FloatingPanelController` (@MainActor) керує `NSPanel` зі стилем `.nonactivatingPanel`, `level=.floating`, `collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]`, показ через `orderFrontRegardless()`.
**Чому.** Панель поверх будь-якого застосунку без крадіжки фокуса → виділення в активній програмі зберігається. Реалізує ADR-0008.

## ADR-0037 — PermissionManager (TCC) ✅
**Рішення.** `PermissionService` (Core) + `PermissionManager` (AppFeature): Accessibility (`AXIsProcessTrusted`/`...WithOptions`), Screen Recording (`CGPreflight/RequestScreenCaptureAccess`), Input Monitoring (`IOHIDCheckAccess/RequestAccess`); deep-link у System Settings. Видача `permissionGranted` у Event Bus.
**Чому.** Keyboard-first + capture потребують явного, прозорого керування дозволами. Працює лише з підписаного бандла (TCC).
**Технічне.** `kAXTrustedCheckOptionPrompt` — небезпечний глобальний `var` під Swift 6 → використано літерал ключа. Білд через `DEVELOPER_DIR=/Library/Developer/CommandLineTools swift build` (активний Xcode не має прийнятої ліцензії).

## ADR-0040 — Etap C: перший повний вертикальний зріз ✅
**Рішення.** Замкнуто сценарій: виділення → ⌥Space → Floating Panel (keyboard-first) → дія → стрімінг → Copy/Replace/Insert.
- **Захоплення контексту — раз, на хоткеї** (доки джерело у фокусі). Додано `ActionRunner.run(action, snapshot:)` — виконання з готовим знімком без повторного збору (панель потім стає key і повторний AX/⌘C дав би порожнечу).
- **Floating Panel**: `FloatingPanel: NSPanel` (override `canBecomeKey=true`) + `.nonactivatingPanel` → отримує клавіатуру, не активуючи Shotleaf; translucent (`.ultraThinMaterial`), позиція біля курсора. UI-стейт-машина — `PanelViewModel` (actions→customPrompt→generating→result), keyboard-first (↑↓/⏎/esc, ⌘C/⌘R/⌘I через `keyboardShortcut`).
- **Streaming** реальний: `ActionOutput.token` додається в `output` наживо.
- **Replace/Insert (простий шлях, без AX-вставки)**: `ResultInserter` — запам'ятати `frontmostApplication` на хоткеї → write clipboard → re-activate джерело → `⌘V` (Insert: →, Return, ⌘V).
- **Mock Mode**: `bootstrap` реєструє local (LM Studio) + Mock; якщо health local не healthy → `setCurrent(mock)`. UI працює без локальної моделі.
- **Custom Prompt**: `CustomPromptAction(prompt:)` (ActionKit) будується з введеного тексту.
- **App**: agent-only (LSUIElement=YES); `MenuBarExtra` (Open Shotleaf / Permissions / Provider / Quit) + `Settings`; старт через `NSApplicationDelegateAdaptor`. Debug-вікно прибрано.
**Архітектура збережена.** Core чистий; AppFeature → лише ContextKit/ActionKit/InferenceKit/AppUI; Kit-модулі не залежать один від одного; зв'язок через Core-протоколи. `Coordinator` — лише оркестрація.
**Перевірено.** `swift build --package-path ShotleafKit` ✓, pbxproj `plutil` OK. Запуск .app — у Xcode користувача.
**Відомий ризик (перевірити на запуску).** Чи отримує non-activating key-панель клавіатуру в accessory-режимі (LSUIElement) без `NSApp.activate`. Якщо ні — фолбек: активувати Shotleaf при show (контекст уже захоплено, тож focus-steal не шкодить; Replace і так реактивує джерело).
**Правки після першого запуску (підтверджено користувачем: панель + клавіатура працюють).**
- Хоткей за замовчуванням ⌥Space → **⌘⇧Space** (⌥Space/⌃Space часто зайняті перемиканням розкладок). Carbon RegisterEventHotKey не потребує TCC.
- Панель: `.titled` → **`.borderless`** (+ `.nonactivatingPanel`, `canBecomeKey` override). Прибрано «світлофор» (close/minimize), що висів у прозорому titlebar поза заокругленим контентом. Закриття — Esc / кнопка Close.
- Підтверджено: реальний конект — LM Studio на :1234 (модель — завантажена в LM Studio; ми шлемо id "local-model"). Mock — лише коли health-check :1234 падає.

## СТАТУС: App Shell — каркас готовий ✅
`swift build` ✓ (AppFeature). `.xcodeproj` згенеровано (plutil OK), збірка .app — у Xcode користувача. App Shell: menu bar, ⌥-Space hotkey, non-activating panel, permission manager, settings — реальний код, фічі-заглушки. Далі: **ContextKit** (selected text/clipboard) → CaptureKit → PerceptionKit → реальні Actions.

---

# Етап ContextKit (мінімальний зріз) ✅

## ADR-0038 — ContextKit: selected text (AX + ⌘C) + clipboard ✅
**Рішення.** `ContextAggregator` наповнює `selectedText` і `clipboardText`. Selected text: спершу Accessibility (`AXFocusedUIElement`→`AXSelectedText`, без зачіпання буфера), fallback — симуляція ⌘C через CGEvent із **збереженням і відновленням** буфера. Clipboard читається через канонічний `SystemClipboard: ClipboardService` (переїхав у ContextKit; одна інстанція ділиться між контекстом і ClipboardExecutor). Джерела за протоколами `ClipboardService`/`SelectedTextReading` → аггрегатор юніт-тестується з моками.
**Чому.** AX чистіший; ⌘C-fallback покриває застосунки без AX, не псуючи буфер. Privacy-first: береться лише те, що в `ContextRequirements`. Мінімальний зріз — рівно для робочого Rewrite/Copy, без «про запас».
**Свідомо відкладено.** active app / browser URL / screen image — додамо, коли дія цього потребуватиме.
**Технічне.** AX-константи (`kAXFocusedUIElementAttribute` тощо) — небезпечні глобальні `var` під Swift 6 → літерали. Білд: `DEVELOPER_DIR=/Library/Developer/CommandLineTools swift build` ✓. `swift test` у цьому середовищі не йде (CLT без `Testing`) — тести Swift Testing підуть у Xcode/CI.

## ADR-0039 — Перший запуск: Debug-вікно + лише Accessibility ⛔
**Скасовано ADR-0040:** Debug-вікно прибрано, `LSUIElement = YES`.
**Рішення.** Для верифікації ContextKit app тимчасово РЕГУЛЯРНИЙ (LSUIElement = NO → Dock + видиме вікно), головна сцена — `DebugView`: live passive AX-виділення + clipboard (таймер 0.5с) і захоплення по ⌥Space (AX→⌘C). Запитуємо лише **Accessibility** (потрібен для AX-читання та ⌘C; Screen Recording для ContextKit НЕ треба). Carbon-хоткей працює без TCC.
**Чому.** Користувач має власноруч запустити й перевірити SelectedTextReader обома шляхами. Видиме вікно + Dock-іконка роблять «запустилось?» очевидним.
**Тимчасово.** LSUIElement повернемо в YES (agent-only), коли panel-UX буде готовий.
**Перевірено.** `swift build --package-path ShotleafKit` ✓; pbxproj `plutil -lint` OK. Збірку .app робить користувач у Xcode (немає повного Xcode/ліцензії тут).

---

# Етап 1 — стабілізація ✅

## ADR-0041 — Буфер обміну позичаємо, а не перезаписуємо ✅
**Рішення.** `PasteboardSnapshot` (ContextKit) зберігає ВСІ елементи й типи pasteboard. ⌘C-fallback відновлює їх лише якщо копіювання справді змінило буфер; Replace/Insert після ⌘V через ~0.5с повертають попередній вміст, якщо користувач нічого не скопіював у проміжку.
**Чому.** Раніше відновлювався лише текст: картинки/файли/rich text у буфері зникали від одного натискання хоткея.
**Альтернативи.** Вставка через AX `kAXSelectedTextAttribute` без буфера (чистіше, але працює не всюди — лишаємо на потім).

## ADR-0042 — Провайдер перевіряється на кожному показі панелі ✅
**Рішення.** `AppContainer.refreshProvider()` після показу панелі (окремою задачею, щоб повільний endpoint не гальмував UI). Mock явно позначений у панелі.
**Чому.** LM Studio, запущений після Shotleaf, раніше не підхоплювався до перезапуску, а Mock тихо віддавав фейкову відповідь.

## ADR-0043 — Прибрано модуль AppUI ✅
**Рішення.** Видалено `AppUI` (лише заглушки; справжні view — `AppFeature/Views`). `CaptureKit` лишається таргетом, але не підключений до `AppFeature`, доки порожній.
**Чому.** Мертвий код вводив в оману щодо того, де живе UI.

---

# Етап 3 — налаштування ✅

## ADR-0044 — Один «primary» провайдер, що переконфігуровується з Settings ✅
**Рішення.** `ProviderKind` (InferenceKit) — єдине джерело дефолтів (URL, потреба в ключі, capabilities, заголовки OpenRouter); `ProviderPreset` будується поверх нього. В `AppContainer` один `OpenAICompatibleProvider(id: "primary")`, який `reconfigure` з `SettingsStore` (рядки) + Keychain (ключ на кожен kind). Mock лишається фолбеком при `unhealthy`.
**Чому.** Реалізує ADR-0023/0024 без перестворення графа; SettingsKit не залежить від InferenceKit (зберігає лише рядки).
**Альтернативи.** Окремий зареєстрований провайдер на кожен kind (зайвий стан, кілька health-check).

## ADR-0045 — Хоткей: пресети + запис власного ✅
**Рішення.** `HotkeyShortcut.all` (5 комбінацій) + «Record shortcut…» (local `NSEvent` monitor у Settings). Записаний хоткей зберігається як рядок-id `custom:<keyCode>:<modifiers>:<title>`. Потрібен ⌘/⌥/⌃ (або F-клавіша), інакше хоткей перехоплював би звичайний набір. На час запису глобальний хоткей на паузі. `setShortcut` при конфлікті повертає попередній.
**Чому.** Без сторонніх бібліотек (KeyboardShortcuts тощо); id-рядок не вимагає змін у SettingsStore.

## ADR-0046 — Обрізання виділення за контекстом ✅
**Рішення.** `PromptBuilder.fit`: ≤ `maxContextTokens × 2` символів (≈ половина вікна при ~4 симв./токен) + маркер `[…truncated]`.
**Чому.** Без токенізатора; захищає від помилки «context length exceeded» на великих виділеннях.

---

# Етап 4 — UX ✅

## ADR-0047 — Retry / Refine на екрані результату ✅
**Рішення.** `PanelViewModel` пам'ятає останню дію і знімок: ⌘↩ — повтор, ⌘E — Refine (CustomPromptAction над попереднім результатом як «виділенням»). Esc у Refine повертає до результату.
**Чому.** Нова логіка не потрібна — повторно використовує ActionRunner і CustomPromptAction.

## ADR-0048 — Історія лише в пам'яті ✅
**Рішення.** Останні 10 результатів у `AppCoordinator.history`, меню «Recent Results» (клік — копіювати). На диск не пишемо.
**Чому.** Privacy-first: результати містять текст користувача. Персистентність — лише як явна опція, якщо попросять.

## ADR-0049 — Онбординг: окреме NSWindow, показ один раз ✅
**Рішення.** `OnboardingWindowController` (titled NSWindow + SwiftUI), три кроки з живим статусом (Accessibility, модель, «спробуй»). Авто-показ при першому запуску (`onboardingCompleted`), далі — «Setup Guide…» у меню.
**Чому.** Accessory-застосунок не має головного вікна; без онбордингу новий користувач не знає про дозвіл і хоткей.

## ADR-0050 — Автозапуск через SMAppService ✅
**Рішення.** `SMAppService.mainApp` register/unregister, перемикач у Settings → General. Працює для встановленого підписаного .app.

---

# Етап 5 — скріншоти та OCR ✅

## ADR-0051 — Вибір області через системний `screencapture -i` (уточнює ADR-0011) ✅
**Рішення.** `ScreenCaptureService.captureRegion()` запускає `/usr/sbin/screencapture -i -x <tmp.png>`: користувач тягне область (Space — вікно), Esc → `AppError.cancelled`. Перед цим `CGPreflightScreenCaptureAccess`, інакше `AppError.permissionDenied`.
**Чому.** Рівно той UI, що й ⌘⇧4, нуль власного оверлею. ScreenCaptureKit-оверлей знадобиться лише для фіч усередині вибору (лупа, анотації) — тоді й замінимо реалізацію за тим самим протоколом `CaptureService`.
**Альтернативи.** Власне прозоре вікно + ScreenCaptureKit (сотні рядків, мульти-монітор, Spaces).

## ADR-0052 — OCR на Vision + OCRExecutor ✅
**Рішення.** `VisionTextRecognizer` (VNRecognizeTextRequest, accurate, автодетект мови) поза актором; `OCRExecutor` (PerceptionKit) виконує `OCRCommand`. Дії `ScreenshotTextAction` (OCR → екран результату з Copy/Replace/Insert) і `AskAboutScreenshotAction` (InferenceCommand з `includeScreenText`: vision-модель отримує картинку, текстова — OCR, як і задумано в ADR-0007).
**Перемикач** «Model can see images» у Settings перекриває дефолт провайдера (`supportsVision`).
**Вхід.** Пункти «Text from Screenshot…» / «Ask about Screenshot…» у панелі та в меню (з меню — без виділеного тексту; Esc нічого не відкриває).

## ADR-0053 — Кілька глобальних хоткеїв в одному сервісі ✅
**Рішення.** `GlobalHotkeyService` тримає хоткеї за рядковими id ("panel", "screenshot-text"): один Carbon-обробник, номер натиснутого хоткея читається з події (`GetEventParameter` → `EventHotKeyID.id`). Вибір користувача (`wanted`) переживає `stop()/start()` (пауза під час запису). Дві дії не можуть мати однакову комбінацію; при конфлікті лишається попередня.
**Скріншот-хоткей:** за замовчуванням ⌘⇧2 (поруч із системними ⌘⇧3/4/5), у Settings — Off / ⌘⇧2 / записати свій; збереження `screenshotHotkey` (nil = дефолт, "off" = вимкнено).

---

# Етап 6 — повноцінні скріншоти

## ADR-0054 — Власний екран вибору замість `screencapture -i` (замінює ADR-0051) ✅
**Рішення.** `RegionPicker` (CaptureKit): спершу заморожує кожен дисплей (`SCScreenshotManager`, без курсора, без вікон Shotleaf), потім показує на кожному екрані `OverlayWindow` (.screenSaver) з `SelectionView` (AppKit, flipped): затемнення поза виділенням, градієнтна рамка, розмір у пікселях, кругла лупа 11×11 px ×12 з кольором, перехрестя, вибір вікна кліком (`CGWindowListCopyWindowInfo`, front-to-back), ↩/F — весь екран, R — повтор останньої області, Esc/ПКМ — скасувати. Обрізка — із замороженого знімка. Вся математика координат — `CaptureGeometry` (тести).
**Чому.** Повноцінні скріншоти потребують лупи й подальших інструментів у самому виборі; системний picker цього не дає.
**Стиль.** `CaptureStyle`: власний фіолетово-бірюзовий акцент, скляні капсули, rounded-шрифт; без системної «скріншотної» іконографії (побажання користувача).
**Обмеження.** Виділення в межах одного дисплея; повтор області — лише в пам'яті.

## ADR-0055 — Айдентика «Листя»: іконка, значок меню, акцент, Dock ✅
**Рішення.** Палітра з референс-фото користувача: глибокий лісовий `#121A12`, мох `#2E4A24`, листя `#4F7F2A`, свіжа зелень `#8FBF3A`, лайм `#C9E86A`. Знак — кутики виділення + м'яка чотирипроменева іскра («виділив — Shotleaf діє»).
- Іконка генерується `scripts/make-icon.swift` → `App/Assets.xcassets/AppIcon` (усі розміри macOS).
- `AccentColor` в asset catalog — глобальний акцент SwiftUI (світла/темна версії).
- Значок меню-бару — template-зображення `BrandMark.menuBarIcon` (той самий знак, macOS сама фарбує).
- Екран вибору перефарбовано (`CaptureStyle`: зелень → лайм).
- «Show in Dock» (за замовчуванням увімкнено): `NSApp.setActivationPolicy(.regular/.accessory)`; клік по іконці в Dock відкриває Settings.

## ADR-0056 — Дизайн-система «Листя» у SwiftUI ✅
**Рішення.** `Views/Theme.swift`: палітра `Leaf` (+ адаптивний `ink`: свіжа зелень у темній темі, глибше листя у світлій), `SparkMark`, `Keycap`, `HintBar`, `LeafButtonStyle`, `ProviderChip`, `FittingScrollText` (висота за текстом, прокрутка понад ліміт). Панель, Settings і майстер першого запуску переведені на неї. Перевірка — рендер у PNG (`PanelPreviewTests`).

## ADR-0057 — Екран вибору як non-activating NSPanel ✅
**Рішення.** `OverlayWindow` — `NSPanel` з `.nonactivatingPanel`, `canBecomeKey`, `hidesOnDeactivate = false`; без `NSApp.activate()`.
**Чому.** Кооперативна активація macOS 14+ могла не активувати Shotleaf → вікно не ставало key → Esc/↩ потрапляли в програму під ним (скасування «не працювало»). Той самий прийом, що й у плаваючої панелі (ADR-0036).

## ADR-0058 — Вікно після знімка + дії з хоткеями ✅
**Рішення.** `HotkeyAction` (capture ⌘⇧1, screenshot-text ⌘⇧2) — необов'язкові хоткеї одним списком (налаштування: `hotkeyID(for:)`, "off" = вимкнено). `ScreenshotWindows` відкриває для кожного знімка окрему non-activating панель (`ScreenshotView` у стилі «Листя», спільний `leafPanelChrome()`): Copy (PNG+TIFF у буфер), Save (Desktop, `Shotleaf yyyy-MM-dd at HH.mm.ss.png`), drag-and-drop файлу в інші програми, Pin (окрема плаваюча панель лише з картинкою), Text/Ask → панель через `PanelViewModel.useScreenshot`.
**Прев'ю дизайну** рендеряться через справжній `NSHostingView` (`renderPreview`), бо `ImageRenderer` не малює AppKit-частини.

## ADR-0059 — Розмір вікна знімка + полотно навколо ✅
**Рішення.** Вікно знімка розмірюється один раз із `NSHostingController.sizeThatFits` (свіжий hosting view дає 0×0, а `Spacer` без обмежень — «нескінченну» ширину; через це вікно ставало не там і обрізалося). Знімок має фіксований розмір по центру «полотна», яке росте разом із вікном (`.resizable` + власна ручка `WindowResizeGrip`, бо системне масштабування для non-activating панелей ненадійне); мінімум — початковий розмір. Полотно — місце для майбутніх анотацій поза знімком (6.3).
**Заголовки вікон:** `BrandLogo` — кутики + іскра без плитки, контрастні до світлої/темної теми.

## ADR-0060 — Анотації: модель у «точках знімка» + один CG-рендерер ✅
**Рішення.** `AnnotationDocument` (@Observable, undo/redo знімками масиву) зберігає `Annotation` з координатами в точках знімка (0,0 — лівий верхній кут знімка, y вниз): мітки «прилипають» до знімка, коли полотно росте, і можуть лежати поза ним. `AnnotationRenderer` малює Core Graphics — і в SwiftUI `Canvas` (`withCGContext`), і при експорті, тож збережене = побачене. Експорт: межі = знімок ∪ мітки (+16 pt, якщо щось поза знімком), фон полотна білий, щільність пікселів оригіналу.
**Інструменти 1–8:** стрілка, рамка, текст, маркер (multiply), розмиття (пікселізація з оригіналу), номерки, гумка (медіана кольору по периметру області), вирізання шматка (стає рухомим; старе місце затирається як гумкою).
**Клавіші:** цифри (не літери) — щоб не конфліктувати з P/T/A; поки вводиться текст мітки, всі одноклавішні скорочення, ↩ і Esc вимкнено, щоб потрапляли в поле. Esc: спершу скинути інструмент, потім закрити.
**Що з чим:** Copy/Save/Pin/drag/Ask — з мітками; Text (OCR) — з чистого оригіналу.

## ADR-0061 — Редагування міток, фокус, власні іконки ✅
**Рішення.** Геометрія редагування — чисті функції `AnnotationEditing` (hit-test із допуском, ручки: кінці стрілки / 4 кути областей; переміщення; зміна розміру з фіксованим протилежним кутом і «перевертанням» замість від'ємних розмірів). Будь-який клік по мітці виділяє її (і нова мітка одразу виділена); тягнення під час руху — живий прев'ю, у документ — один крок undo по відпусканню. ⌫ видаляє; колір/товщина з панелі застосовуються до виділеної. Перетягування знімка в інші програми — див. ADR-0062.
**Фокус** — `.focus(rect)`: затемнення знімка поза областями. Порядок малювання: мітки, що змінюють сам знімок (blur/erase/cut) → затемнення фокусу → накладні мітки (стрілки, рамки, текст…), щоб вони ніколи не тьмяніли.
**Іконки** — власні (`ToolIcons.swift`, Canvas, 18-pt сітка, заокруглені штрихи), без SF Symbols.

## ADR-0062 — Перетягування знімка цілим ✅
**Рішення.** `DragOutView` (AppKit, `NSDraggingSource`) лежить над знімком і через `hitTest` бере натискання лише в режимі Select і коли під курсором немає мітки; тоді тягнення стартує системну drag-сесію файлу з усім результатом (мітки включно), курсор — «рука». Над міткою або з інструментом клік проходить до полотна анотацій. Чип «Drag» прибрано (він не працював: над заголовком лежала зона перетягування вікна).

## ADR-0063 — Овал, обрізка у двох режимах, редагування тексту ✅
**Рішення.** `.ellipse` — як рамка (кути, товщина). `.crop(rect)` — одна на знімок (нова замінює стару): на екрані вуаль + пунктир поза нею, експорт = рівно ця область; вибирається за край, щоб клікати мітки всередині. **Apply crop** — `AnnotationDocument.applyCrop`: базова картинка (`Base`) замінюється обрізаною, мітки зсуваються (`shiftedWithPicture`: у вирізаного шматка зсувається і джерело), undo-знімки містять і мітки, і базу. Нові інструменти на літерах O/C — цифри 1–9 лишилися незмінними. Подвійний клік по тексту відкриває його в полі; порожній текст видаляє мітку.

## ADR-0064 — Вбудована модель: mlx-swift-lm 3.x, Gemma 4 E2B (VLM), завантаження на вимогу ✅
**Рішення.** Окремий таргет `EmbeddedKit` (важкі залежності тільки там): `mlx-swift-lm` (MLXVLM, трейт FoundationModels вимкнено — потребує SDK macOS 27) + `swift-huggingface`/`swift-transformers` через макроси `MLXHuggingFace`. Модель `mlx-community/gemma-4-e2b-it-4bit` (~3.6 ГБ, бачить зображення) — у стандартному кеші Hugging Face, завантажується кнопкою в Settings, вантажиться в пам'ять при першому запиті й лишається до виходу. `ProviderKind.embedded` → `EmbeddedProvider` у тому ж реєстрі, що й API-провайдери; без завантаженої моделі — Mock.
**Чому.** Офлайн, без ключа; не роздуває застосунок на 3.6 ГБ. API-провайдери лишаються поруч.
**Наслідки.** Збірка лише через xcodebuild (Metal-шейдери MLX; потрібен компонент Metal Toolchain) з `-skipMacroValidation`. `swift build`/`swift test` компілюють, але модель у тестах не запускається.

## ADR-0065 — Дописування на базовій моделі, не на інструктивній ✅
**Рішення.** Inline completion бере окрему модель `mlx-community/gemma-4-e2b-4bit` (база, без instruct), завантажену лише мовною частиною через `LLMModelFactory`. Промпт — сам текст перед курсором (кінцеві пробіли зрізано), жадібна генерація до 14 токенів, `repetitionPenalty` 1.15, до кінця рядка; повтори пар слів відрізаються. Затримка перед запитом 150 мс.
**Чому.** Instruct-модель на сирому тексті зациклювалась, а з інструкцією (чат-шаблон + «повтори останнє слово») — повільна й менш природна. Так роблять подібні інструменти (base-модель як «продовжувач тексту»).
**Далі.** Повторне використання KV-кешу між натисканнями (префікс майже не змінюється) — основний резерв швидкості; token healing для дописування слова.

## ADR-0066 — Швидкість дописування: Release-збірка й повторне використання KV-кешу ✅
**Рішення.** `scripts/run.sh` збирає Release (MLX у Debug помітно повільніший). Модель дописування тримає свій KV-кеш між запитами: новий промпт, що починається так само (≥ половини і ≥ 16 токенів), перемотує кеш до спільного початку й дочитує лише нові токени; інакше — новий кеш (зокрема коли кеш уже вийшов за sliding window 512 і точна перемотка неможлива). Контекст скорочено: 600 знаків тексту + 400 знаків з екрана.
**Як перевірено.** `Shotleaf --completion-eval` (власні приклади, не текст користувача): друк у довгій нотатці — перший токен 0.04 с замість ~0.3 с; відповіді з кешем і без (`SHOTLEAF_NO_PROMPT_CACHE=1`, `SHOTLEAF_NO_PENALTY=1`) збігаються до числового шуму.

## ADR-0067 — Фокус: скріншоти, текст зі скріншотів, дописування; без ШІ-панелі ✅
**Рішення.** Прибрано ШІ-панель (Переписати / Пояснити / Перекласти / Підсумувати / Свій запит / Запитати про скріншот), кнопку «Запитати ШІ» у вікні скріншоту, вбудовану чат-модель (Gemma 4 E2B it, VLM) і провайдерів (OpenAI-сумісні, LM Studio, Mock), налаштування ключів і перекладу, «Останні результати». Видалено модулі InferenceKit, ActionKit, ContextKit, InferenceDemo; Core звужено до скріншотів, OCR, дозволів і хоткеїв. ⌘⇧1 (текст зі скріншоту) тепер — OCR на Mac і віконце з редагованим текстом (⌘↩ копіює все).
**Чому.** Вбудована 2B-модель слабка для переписування й перекладу, а API (GPT, Claude) — дорого для власника; без якісної моделі панель не варта місця. Дописуванню ж потрібні саме локальність і швидкість — воно лишається на базовій Gemma (ADR-0065/0066).
**Наслідки.** Мінус ~3.6 ГБ на диску й ~2.5 ГБ пам'яті; менше коду й налаштувань. Код панелі — в історії git (коміт перед цим ADR), якщо колись повернемо з сильною моделлю. ADR-0007, 0023/0024 та інші про провайдерів — історичні.

## ADR-0068: Renamed to Shotleaf (2026-10-12)

The working name (APILA) was taken by other apps. The app is now **Shotleaf**,
bundle `dev.syvyj.shotleaf`, under the developer domain syvyj.dev (site and links on subdomains).
Everything is Shotleaf now: the Xcode project/target, the ShotleafKit package, identifiers (Keychain item,
pasteboard type, the link server's service). `AppInfo` (Core) holds the name and the support folder; on the
first launch it moves Application Support/APILA → Shotleaf, moves the Keychain key, and
copies the old `app.apila.APILA` defaults once (not the Keychain flag, and the setup guide shows again:
macOS treats the new bundle as a new app, so permissions must be granted again).

## ADR-0069: Open source under GPL-3.0, builds on GitHub Releases, no Developer ID yet (2026-10-13)

There are many apps like Shotleaf, so closed code protects little; open code earns trust for an app that
reads the clipboard and the keyboard, and fits donations. The code is **GPL-3.0-or-later** (all
dependencies are MIT or Apache-2.0, which GPL-3.0 accepts). Builds are a DMG on **GitHub Releases**
(`Syvyj/shotleaf`); the site's download button points at `releases/latest`.

No Developer ID for now ($99 a year): the first open needs "Open Anyway" in Privacy & Security, explained on
the site and in the README. Releases are signed with the self-signed "Shotleaf Local Signing" certificate
rather than ad hoc, so the designated requirement (bundle ID + certificate) stays the same across updates
and macOS should keep the permissions; to be checked on a second Mac before the first release. Revisit
Developer ID and notarisation if the install step puts people off.

## ADR-0070: Updates are signed with an update key (2026-11-11)

Until 0.2.0 the in-app update trusted the checksum file from the same GitHub release as the disk image, so
it only caught a broken download; whoever could change the release got their image mounted, and only the
signature check on the app inside stopped them. From 0.2.1 each release also carries
`Shotleaf.dmg.sha256.sig`: the checksum file signed with an Ed25519 key ("Shotleaf Update Signing" in the
login keychain, made by `scripts/make-signing-cert.sh`, used by `scripts/make-release.sh` through
`scripts/update-key.swift`). The app holds the public half (`Updates.publicKey`) and checks the signature
before it downloads or opens the image; no signature, no update. The designated-requirement check stays.

The private key can't be made again: back it up with the "Shotleaf Local Signing" certificate. Losing it
means users update once by hand to a build with a new public key. Unlike the certificate it never expires,
so it also keeps updates checkable if the certificate's 2036 end comes first; `make-release.sh` refuses to
build within a year of that date.

## ADR-0071: Text completion removed (2026-11-19)

Inline completion (Gemma 4 E2B on MLX, ADR-0006, ADR-0066) didn't earn its place: the owner didn't use it,
its suggestions fell short of dedicated tools, it held about 2.5 GB of memory while typing (once ~12 GB
before the MLX cache was capped in 0.2.2) and it needed a 3.6 GB download. The emoji picker and typo
fixes ran on its keyboard watcher and went with it. Shotleaf now has no third-party libraries at all
(MLX, swift-transformers and swift-huggingface were only for the model), so the third-party licences
page went too. The first launch of a version without it deletes the downloaded model from the Hugging
Face cache (`HF_HUB_CACHE` / `HF_HOME` respected), the kept writing samples and the completion settings
(`LeftoverCompletion`). ADR-0006, ADR-0066 and the completion parts of later ADRs are history.

## ADR-0072: Screen recording with SCRecordingOutput, H.264, no audio, no video links (2026-11-25)

Recording (⌘⇧6) uses `SCRecordingOutput`, which ScreenCaptureKit has had since macOS 15: the system writes the
MP4 and encodes in hardware, and the stream is configured with `showsCursor` and `showMouseClicks`, so the system draws the cursor and highlights clicks.
The other way, `SCStream` plus our own `AVAssetWriter`, gives control over each frame but means much more
code, with timing and memory to get right, which a 20–30 second clip of a bug doesn't need. The price is that
Apple decides how clicks look and what the bitrate is. Trim uses `AVAssetExportSession`; "Under 8/10/25 MB"
re-encodes with `AVAssetWriter` at a bitrate worked out from the length.

The format is H.264, up to 30 fps, in native pixels. HEVC is smaller, but Telegram on older Android phones
sometimes can't play it, and the point of a recording is that it plays wherever it is sent. No audio in 0.5.0:
it would need the microphone permission and a choice of source, and the bug-report case doesn't need it.

No video links: `s.syvyj.dev` stays pictures only. A video would change what the free link service stores and
costs, and the size limits there were made for pictures. Share the file itself (Copy, Drag, Save).

A GIF is built with ImageIO (frames from `AVAssetImageGenerator`). ImageIO can't write a GIF as a stream: every
frame is held in memory until the file is finished. So a GIF is 12 fps with the long side at most 960 px, and
a long clip gets a smaller size under a fixed pixel budget (frames x width x height), so memory stays bounded.

Recordings, GIFs and compressed copies live in `TempFolder` and are removed at the next launch, not when the
window closes: the app a file was pasted into may read it late. A compressed copy on the pasteboard is a JPEG
plus its file URL, marked as Shotleaf's own (`ClipboardHistory.ownType`) so the history doesn't store it again
as a large PNG.

## ADR-0073: Editor zoom; marks are measured in the shot's own points (2026-12-27)

Marks used to be stored in the points of the shrunken preview, so on a 24 000 px shot they were exported about
15 times too big. They are now in the shot's own points (pixels / screen scale), whatever the zoom. `EditorZoom`
is pure geometry (scale, origin, limits); the view keeps only the zoom and the scroll position, and the limits are
applied on reading, so a crop, an undo or a resized window can't leave the shot out of view. Hit areas and
handles are measured on screen, line widths and text in the shot.

A shot that would shrink more than twice opens by its short side, at most at 100 %, from the top; the rest open whole.

No `NSScrollView`: the canvas also shows marks outside the shot, and its gestures, drag-out view and Live Text
would all have to move into the document view. A local event monitor (`CanvasScroll`) takes the wheel and the
pinch over the canvas instead. The canvas doesn't scroll by itself while a mark is being drawn.

## ADR-0074: Marks are kept in a file beside each recent shot (2026-12-27)

`Recent/<time>.png` stays the shot as taken; `Recent/<time>.marks` (JSON, `SavedMarks`) holds what was drawn on it,
the picture after a crop or a removed background, the backdrop and the watermark. It is written when the editor
closes, copies or saves, or Shotleaf quits, and only if something changed; it goes when the shot goes. It records the shot's size in
points, so marks stay in place when it reopens on a screen of another density. Restoring is one undo step: ⌘Z gives
the untouched shot, which is also the only way back from an applied crop.

One editor per recent shot: opening it again brings its window forward, so two windows can't overwrite each other's marks.

## ADR-0075: Window corners are cut out of the frozen screen (2026-12-27)

A window picked with a click is still cropped from the frozen screen, so menus, tooltips and the moment itself are
kept. macOS then gives the window alone (`SCContentFilter(desktopIndependentWindow:)`, no shadow), and only its
transparency is used, only in the corners (`WindowShape`). No corner radius is guessed: it differs between macOS
versions and apps. If the window is gone or was resized meanwhile, the plain crop is used. Exports keep the corners
clear unless a mark sticks out of the shot (then the canvas is white); JPEG is always on white.

Recent recordings are only listed: their files already stayed until the next launch (ADR-0072), so nothing new is kept.
