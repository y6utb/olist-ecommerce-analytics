# Olist E-commerce Analytics

Аналитический кейс на реальных данных бразильского маркетплейса **Olist**:
~100 тыс. заказов за сентябрь 2016 — октябрь 2018. Полный цикл: загрузка сырых CSV в PostgreSQL,
SQL-витрины (когорты, LTV, RFM, ABC), разведочный анализ в Python и итоговый дашборд в Power BI.

**Стек:** PostgreSQL · SQL (CTE, оконные функции) · Python (pandas, Plotly) · Power BI (PBIP, DAX)

## Пайплайн

```mermaid
flowchart LR
    A["Kaggle Olist<br/>8 CSV, ~100 тыс. заказов"] --> B["PostgreSQL<br/>DDL + COPY"]
    B --> C["SQL-витрины<br/>когорты · LTV · RFM · ABC · KPI"]
    C --> D["EDA<br/>pandas + Plotly"]
    C --> E["BI-views + CSV-экспорт"]
    E --> F["Power BI<br/>3 страницы, 7 DAX-мер"]
```

## Бизнес-вопросы

1. **Как растёт бизнес и откуда приходит выручка?** — динамика по месяцам, география по штатам.
2. **Возвращаются ли клиенты и сколько они приносят?** — когортное удержание, LTV, RFM-сегменты.
3. **Что продаётся и как качество доставки влияет на оценки?** — ABC-анализ категорий, связь опозданий доставки с оценками отзывов.

## Ключевые выводы

- **Выручка R$ 15,74 млн, 98 207 заказов, средний чек R$ 160.** Быстрый рост до пика в ноябре 2017 (Black Friday, ~R$ 1,2 млн/мес), дальше плато около R$ 1 млн/мес.
- **40% выручки даёт один штат — Сан-Паулу** (R$ 5,9 млн); вместе с Рио-де-Жанейро и Минас-Жерайс — больше половины.
- **Удержание почти нулевое:** 96,9% клиентов покупают ровно один раз, повторные покупки — 3,04%, когортное удержание после первого месяца — меньше 1%. Кривые LTV плоские: ценность клиента ≈ один средний чек. Это главная точка роста — CRM, e-mail-маркетинг, программы возврата.
- **RFM подтверждает:** сегменты «Чемпионы» (R$ 4,8 млн) и «Ценные под риском» (R$ 4,6 млн) сопоставимы — заметную часть лучших клиентов бизнес теряет.
- **Ассортимент — классическое Парето:** группа A (около четверти категорий) даёт 80% выручки; топ-категории — health_beauty, watches_gifts, bed_bath_table.
- **Сервис напрямую бьёт по рейтингу:** медианная доставка — 10 дней; среди заказов с оценкой «1» опоздали 37,6%, с оценкой «5» — только 5%. Средняя оценка вовремя доставленных заказов — 4,28 против 2,55 при опоздании. Контроль сроков доставки — самый явный рычаг подъёма рейтинга (сейчас 4,10).

## Дашборд Power BI

Три страницы, тёмная тема, модель-«звезда» на 6 PostgreSQL-views + таблица дат,
7 DAX-мер (выручка, заказы, клиенты, средний чек, % повторных покупок, % опозданий, средняя оценка).

### Обзор продаж
![Обзор продаж](powerbi/screenshots/01_overview.png)

### Клиенты: удержание и ценность
![Клиенты](powerbi/screenshots/02_customers.png)

### Товары и сервис
![Товары и сервис](powerbi/screenshots/03_products_service.png)

Файлы: [`powerbi/olist_dashboard.pbix`](powerbi/olist_dashboard.pbix) — открывается сразу (данные внутри);
[`powerbi/olist_dashboard.pbip`](powerbi/olist_dashboard.pbip) — исходники проекта в текстовом формате PBIP/PBIR
(модель подключается к локальному PostgreSQL).

## Структура репозитория

```
├── data/                          # исходные CSV Olist (Kaggle)
├── sql/
│   ├── 01_create_tables.sql       # DDL
│   ├── 02_load_data.sql           # загрузка CSV (\copy)
│   ├── 03_cohort_retention.sql    # когорты и удержание
│   ├── 04_ltv.sql                 # накопленный LTV по когортам
│   ├── 05_rfm.sql                 # RFM-сегментация
│   ├── 06_abc.sql                 # ABC-анализ категорий
│   ├── 07_kpi.sql                 # сводные KPI
│   └── 08_powerbi_export.sql      # BI-views + экспорт CSV
├── notebooks/eda.ipynb            # EDA: pandas + Plotly
├── powerbi/
│   ├── olist_dashboard.pbip       # проект Power BI (PBIP)
│   ├── olist_dashboard.Report/    # PBIR-описание отчёта (JSON)
│   ├── olist_dashboard.SemanticModel/
│   ├── olist_dashboard.pbix       # готовый файл для просмотра
│   ├── data/                      # CSV-выгрузки витрин
│   └── screenshots/
└── requirements.txt
```

## Как воспроизвести

1. **База данных** (PostgreSQL 14+):

   ```bash
   createdb olist
   psql -d olist -f sql/01_create_tables.sql
   psql -d olist -f sql/02_load_data.sql        # запускать из корня проекта
   psql -d olist -f sql/03_cohort_retention.sql
   psql -d olist -f sql/04_ltv.sql
   psql -d olist -f sql/05_rfm.sql
   psql -d olist -f sql/06_abc.sql
   psql -d olist -f sql/07_kpi.sql
   psql -d olist -f sql/08_powerbi_export.sql
   ```

2. **EDA:**

   ```bash
   python -m venv venv
   venv\Scripts\pip install -r requirements.txt
   ```

   и открыть `notebooks/eda.ipynb` (VS Code / Jupyter).

3. **Дашборд:** открыть `powerbi/olist_dashboard.pbix` в Power BI Desktop — данные уже внутри.
   Для работы с исходниками (`.pbip`) нужен локальный PostgreSQL с базой `olist` из шага 1.

## Данные

[Brazilian E-Commerce Public Dataset by Olist](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) (Kaggle) —
реальные обезличенные заказы маркетплейса. В `data/` — 8 CSV-файлов датасета (без geolocation, он в проекте не используется).
