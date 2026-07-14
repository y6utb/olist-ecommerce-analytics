# Power BI: сборка дашборда Olist

> Это пошаговый гайд по ручной сборке дашборда «с нуля» на CSV-выгрузках.
> Итоговый проект (`olist_dashboard.pbip`) подключается к тем же витринам
> напрямую как к views PostgreSQL (`v_orders_fact` и т.д.) — структура модели,
> связи и меры совпадают с описанными ниже.

Данные: `powerbi/data/*.csv` — выгрузка SQL-витрин (`sql/08_powerbi_export.sql`).

## Файлы

| Файл | Грань | Для чего |
|---|---|---|
| `orders_fact.csv` | заказ | KPI, динамика, география, доставка |
| `items_fact.csv` | позиция заказа | категории, средний состав заказа |
| `rfm_customers.csv` | клиент | сегменты RFM |
| `cohort_retention.csv` | когорта × месяц | матрица retention |
| `ltv.csv` | когорта × месяц | кривые LTV |
| `abc_categories.csv` | категория | ABC-анализ |

## Шаг 1. Импорт

Главная → Получить данные → Текст/CSV → загрузить все 6 файлов.
В Power Query проверить типы: `order_date`, `order_month`, `cohort_month` — Дата;
`revenue`, `monetary`, `ltv` — Десятичное число.

## Шаг 2. Модель (вкладка «Модель»)

Связи (все «один ко многим», однонаправленные):

- `orders_fact[order_id]` 1—* `items_fact[order_id]`
- `rfm_customers[customer_unique_id]` 1—* `orders_fact[customer_unique_id]`

Витрины `cohort_retention`, `ltv`, `abc_categories` — отдельные таблицы без связей
(готовые агрегаты, используются на своих страницах напрямую).

Создать таблицу дат (Моделирование → Создать таблицу):

```dax
Календарь = CALENDAR(DATE(2016,9,1), DATE(2018,10,31))
```

связать `Календарь[Date]` 1—* `orders_fact[order_date]`, пометить как таблицу дат.

## Шаг 3. DAX-меры

Создать пустую таблицу «_Меры» (Главная → Ввести данные) и в ней:

```dax
Выручка = SUM(orders_fact[revenue])

Заказы = DISTINCTCOUNT(orders_fact[order_id])

Клиенты = DISTINCTCOUNT(orders_fact[customer_unique_id])

Средний чек = DIVIDE([Выручка], [Заказы])

Повторные клиенты =
CALCULATE(
    DISTINCTCOUNT(rfm_customers[customer_unique_id]),
    rfm_customers[is_repeat_customer] = TRUE()
)

Repeat Rate % =
DIVIDE([Повторные клиенты], DISTINCTCOUNT(rfm_customers[customer_unique_id]))

Опоздания % = AVERAGE(orders_fact[is_late])

Средняя оценка = AVERAGE(orders_fact[review_score])

Медиана доставки, дн = MEDIAN(orders_fact[delivery_days])

Выручка PY =
CALCULATE([Выручка], SAMEPERIODLASTYEAR('Календарь'[Date]))

Выручка YoY % =
DIVIDE([Выручка] - [Выручка PY], [Выручка PY])
```

Форматы: проценты — «Процент», деньги — «Десятичное число» с разделителем
(в данных бразильский реал, символ R$ можно задать пользовательским форматом).

## Шаг 4. Страницы

### 1. Обзор (Executive)
- Карточки: Выручка, Заказы, Средний чек, Repeat Rate %, Средняя оценка
- Линейный/столбчатый: Выручка по `Календарь[Date]` (месяц) — виден рост и пик Black Friday 2017
- Карта или столбчатая: Выручка по `customer_state` (SP ≈ 40%)
- Срез: год / штат

### 2. Клиенты (Retention & RFM)
- Матрица: строки `cohort_retention[cohort_month]`, столбцы `month_number`,
  значения `retention_pct` → условное форматирование «Цветовая шкала».
  Главный визуал проекта: видно, что после месяца 0 удержание <1%
- Линейный: `ltv[ltv]` по `month_number`, легенда — `cohort_month` (кривые почти плоские)
- Столбчатая + таблица: клиенты и выручка по `rfm_customers[segment]`
- Карточка-инсайт: «96.9% клиентов покупают один раз»

### 3. Товары и сервис
- Столбчатая: `abc_categories` — выручка по категориям, цвет = `abc_group`
- Линейная/парето: `cumulative_pct` по категориям
- Кластеризованная: Средняя оценка и Опоздания % по `review_score`
  (или диаграмма рассеяния: доставка дн × оценка)
- Гистограмма: `delivery_days` (сгруппировать поле по 5 дней)

## Шаг 5. Оформление

- Тема: Вид → Темы → сдержанная (Executive / City park)
- Один акцентный цвет для выручки, серый для контекста
- Заголовок каждой страницы = вывод, а не название («Удержание почти нулевое —
  бизнес живёт на привлечении», а не «Когортный анализ»)

## Шаг 6. Для GitHub

1. Сохранить как `powerbi/olist_dashboard.pbix`
2. Скриншоты каждой страницы → `powerbi/screenshots/*.png` (вставить в README)
