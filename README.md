# FridgeChef 3.0

Обновление существующего Flutter-приложения FridgeChef. Существующие локальные данные
SharedPreferences сохраняются: расширение модели `Product` читает старый JSON и
добавляет необязательные поля, не требуя миграции пользовательских данных.

## Что добавлено в 3.0

- Реальный Android-сканер штрихкодов на `mobile_scanner`: EAN-13, EAN-8, UPC-A,
  UPC-E и QR. При неизвестном коде доступно ручное добавление.
- Поиск карточки товара по штрихкоду через Open Food Facts API v3.
- Получение точного изображения только из карточки найденного штрихкода; если
  изображения нет, UI использует нейтральную заглушку.
- Сохранение штрихкода, бренда, упаковки, URL, источника и даты добавления продукта в локальной модели; старые записи остаются без выдуманной даты покупки.
- История последних 100 сканирований.
- Вызов поиска цен Open Prices для точного штрихкода с фильтром по явно совпадающему
  городу; для Shopoclick подключено чтение загруженного в Supabase каталога с точным
  сопоставлением названия, бренда и фасовки. Отображается дата наблюдения и отметка свежести (до 14 дней); пустой результат
  не трактуется как отсутствие товара в магазине.
- В корзине доступны фотографии распознанных товаров и переход к найденным наблюдениям цен;
  добавлен фильтр сетей «Все магазины», «Пятёрочка», «Магнит», «Перекрёсток».
- ИИ больше не должен генерировать фиктивные цены: планировщик оставляет стоимость
  неподтверждённой, пока не найдено ценовое наблюдение.
- В планировании добавлен срок 30 дней; ИИ-оценки стоимости скрыты, если нет проверенного источника.
- SQL-схема Supabase и Edge Function для импорта Shopoclick JSON/GZIP-выгрузки.
- Android CAMERA permission в скрипте подготовки платформы CI.

## API и источники

### Open Food Facts

`GET https://world.openfoodfacts.org/api/v3/product/{barcode}.json`

Используется для названия, бренда, количества/фасовки, состава и изображения.
Данные открытые, но полнота карточек зависит от сообщества. В приложении задан
идентифицирующий User-Agent. Соблюдайте актуальные лимиты и правила API:
https://openfoodfacts.github.io/documentation/docs/Product-Opener/api/

### Open Prices

`GET https://prices.openfoodfacts.org/api/v1/prices?product_code={barcode}`

Это пользовательские наблюдения цены, часто с подтверждением фотографией чека/ценника,
а не каталог гарантированного наличия или live-цены. Приложение принимает наблюдения
только при явном совпадении города с городом в настройках. Источник:
https://prices.openfoodfacts.org/api/docs

### Shopoclick

Shopoclick is integrated as a **server-side JSON/GZIP feed importer**, not as a
public unauthenticated API. The mobile app never downloads a private feed URL or
stores a server secret. The Edge Function downloads the city feed, imports
products, product images, store chains and dated price observations into Supabase.
The app reads only the resulting public catalogue using a Supabase publishable key.

According to the published Shopoclick data page checked on 13 December 2026:
- 18 Russian cities are listed, including Moscow and Saint Petersburg; Orenburg is
  not in the published list.
- A city file contains `products`, `prices`, `stores`, `categories` and
  `attribution` blocks; the file is a gzip-compressed JSON, around 5 MB.
- Cities are refreshed approximately twice per week.
- The free personal-project/research use requires an active “Цены: Шопоклик”
  link on every screen/page showing their prices. The data must not be resold
  or passed to third parties.
- Store coverage depends on the selected city and its actual feed. The app must
  not infer stock from the presence/absence of a price observation.

Request the feed from https://shopoclick.ru/dannye. The request form/provider
must issue the city-specific feed URL; FridgeChef cannot generate that private
URL itself. Until it is issued and configured, Shopoclick prices remain
unavailable (no sample or guessed prices are displayed).

The importer accepts only HTTPS feed URLs, handles gzip, uses string-safe
external IDs, imports product image URLs into `product_images`, and writes
dated price observations. It validates required blocks and records success or
failure in `price_update_logs`.

## Supabase setup

1. Создайте/выберите проект Supabase.
2. Откройте SQL Editor и выполните:
   `supabase/migrations/202612130001_fridgechef_v3.sql`
3. В Edge Function Secrets задайте:
   - `SUPABASE_URL`
   - `SUPABASE_SERVICE_ROLE_KEY` (только серверный secret, никогда не в APK)
   - `IMPORT_SECRET` (длинный случайный секрет для защиты вызова функции)
   - `SHOPOCLICK_FEED_URL` (персональная ссылка Shopoclick на JSON или GZIP JSON)
   - `SHOPOCLICK_CITY` (точное название города из этой выгрузки)
4. Добавьте GitHub Actions Secrets `SUPABASE_URL` и `SUPABASE_PUBLISHABLE_KEY`
   (или передайте эти значения через `--dart-define` при локальной сборке APK).
   Мобильное приложение использует только publishable key для чтения публичного каталога.
5. Установите Supabase CLI и свяжите папку с проектом:
   `supabase link --project-ref <PROJECT_REF>`
6. Разверните функцию:
   `supabase functions deploy import-shopoclick`
7. Вызовите функцию POST-запросом с заголовком
   `Authorization: Bearer <IMPORT_SECRET>`.
8. Повторяйте импорт по расписанию через Supabase Cron/внешний scheduler с частотой,
   разрешённой вашим тарифом/условиями выгрузки.

Миграция создаёт каталог, наблюдения цен, списки покупок, историю сканирований,
рецепты, избранное и журнал импорта; включает RLS. Каталог читается публично, а
пользовательские данные ограничены `auth.uid()`. Мобильное приложение исходного архива не содержало Supabase URL, publishable key,
авторизации или синхронизации. В версии 3.0 добавлено чтение публичного каталога
цен Shopoclick из Supabase REST API при переданных `SUPABASE_URL` и
`SUPABASE_PUBLISHABLE_KEY`; пользовательская авторизация и синхронизация личных
данных между устройствами пока не активированы. Существующий локальный режим продолжает работать.

## Shopoclick importer

Edge Function импортирует только явно настроенный город. Она:
- скачивает предоставленный владельцем проекта feed URL;
- распаковывает gzip, если файл сжат;
- проверяет структуру `products`, `stores`, `prices`;
- upsert-ит каталог, магазины и датированные наблюдения;
- пишет успешный/ошибочный результат в `price_update_logs`.

Не используйте ссылку, полученную без разрешения Shopoclick. Не передавайте выгрузку
третьим лицам и соблюдайте условия атрибуции/лицензии.

## Android permissions and scanner

GitHub Actions генерирует Android platform через `flutter create`, затем
`scripts/patch_android.py` добавляет INTERNET, уведомления и CAMERA. Камера запрашивается
плагином при открытии сканера. Проверьте разрешение камеры на реальном Android-устройстве.

## Build APK

1. Push проекта в `main` или `master`.
2. Откройте GitHub → Actions → Build APK.
3. Скачайте artifact `FridgeChef-apk`.

Для сборки с подключённым каталогом:

```bash
flutter build apk --release \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_xxx
```

Локально (при установленном Flutter stable и Android SDK):

```bash
flutter create --platforms=android --org com.fridgechef --project-name fridgechef .
flutter pub get
dart run flutter_launcher_icons
python3 scripts/patch_android.py
flutter build apk --release
```

## Что требует внешнего доступа / ещё не подключено

- Shopoclick: персональная ссылка JSON по каждому городу и соблюдение условий доступа.
- Оренбург: отдельный разрешённый источник цен; Shopoclick в опубликованном перечне города не показывает.
- Перекрёсток/Пятёрочка/Магнит: фактическое присутствие каждой сети подтверждается только конкретной городской выгрузкой.
- Supabase cloud sync/auth: требуется проект, URL и publishable key; в исходном ZIP их не было.
- Push price alerts: для фонового обновления нужны настроенный backend/scheduler и разрешения ОС.
- Полноценная multi-store корзина с пересчётом цены за кг/л требует импорта фасовок и unit-price полей из партнёрского фида; не выдаётся как готовая функция без данных.
- Распознавание продуктов по фото не добавлено: не найден настроенный/разрешённый CV endpoint и не было ключей модели.

## Tests / verification

В среде подготовки архива Flutter/Dart SDK отсутствовал, поэтому `flutter analyze`,
Android build и тест камеры на физическом устройстве выполнить здесь невозможно.
Перед публикацией запустите их в GitHub Actions/локальной Flutter-среде. Не считайте
APK проверенным до успешного CI build и теста камеры на Android.
