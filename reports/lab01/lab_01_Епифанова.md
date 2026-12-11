# Лабораторная работа №1
## Установка PostgreSQL и DBeaver. Первый цикл резервного копирования и восстановления

**Студент:** Епифанова Татьяна  
**Группа:** ПИ 4-2  
**ОС:** Windows 10  
**СУБД:** PostgreSQL 17.11 (64-bit, Windows)  

## 1. Цель работы

Подготовить локальную среду для работы с PostgreSQL, подключиться к серверу через DBeaver, создать и изучить учебную базу Chinook, выполнить резервное копирование, удалить исходную базу, восстановить её из резервной копии и проверить результат. Дополнительно построить ER-диаграмму базы данных.

## 2. Используемое программное обеспечение

По результату запроса `SELECT version()` на скриншоте [screenshots/01_postgresql_version.png](screenshots/01_postgresql_version.png) подтверждена версия:

`PostgreSQL 17.11 on x86_64-windows, compiled by msvc-19.44`

На скриншоте интерфейса DBeaver [screenshots/06_chinook_deleted.png](screenshots/06_chinook_deleted.png) отображается версия DBeaver 26.2.0. В отчёте о выполнении также указано, что служба `postgresql-x64-17` была запущена. 

Подключение выполнялось к локальному серверу PostgreSQL. В проверочном запросе использовалась база `chinook`; соединение с сервером подтверждается успешным выполнением SQL-запросов в DBeaver.

## 3. Создание и проверка базы Chinook

В схеме `public` обнаружены следующие 11 таблиц (подтверждение — [screenshots/02_list_of_tables.png](screenshots/02_list_of_tables.png)):

1. `album`
2. `artist`
3. `customer`
4. `employee`
5. `genre`
6. `invoice`
7. `invoice_line`
8. `media_type`
9. `playlist`
10. `playlist_track`
11. `track`

По результату запроса подсчёта строк ([screenshots/03_numbers_of_records_in_each_table.png](screenshots/03_numbers_of_records_in_each_table.png)) получены следующие значения:

| Таблица | Количество строк |
|---|---:|
| album | 347 |
| artist | 275 |
| customer | 59 |
| employee | 8 |
| genre | 25 |
| invoice | 412 |
| invoice_line | 2 240 |
| media_type | 5 |
| playlist | 18 |
| playlist_track | 8 715 |
| track | 3 503 |
| **Итого** | **15 607** |

Общее количество 15 607 строк отдельно подтверждено запросом на скриншоте [screenshots/04_total_number_of_records.png](screenshots/04_total_number_of_records.png).

Список внешних ключей получен отдельным запросом; результат показан на [screenshots/05_list_of_foreign_keys.png](screenshots/05_list_of_foreign_keys.png). Он подтверждает наличие связей между основными таблицами Chinook.

## 4. Резервное копирование

В комплекте представлен Plain SQL-дамп:

- `dump-chinook-202611251752.sql`

В файле указано, что исходная версия сервера и версия `pg_dump` — 17.11. Размер файла — 421 506 байт.

Формат Plain SQL представляет собой текстовый SQL-дамп. Для восстановления такого файла используется `psql` либо SQL-восстановление средствами клиента; утилита `pg_restore` предназначена для архивных форматов Custom, Directory и Tar, а не для Plain SQL.

В переданном комплекте отсутствует отдельный скриншот окна DBeaver с настройками и сообщением об успешном завершении операции Dump. Наличие самих дампов подтверждено файлами в архиве.

### Происхождение учебных контактов

Дамп сверен с [официальным SQL Chinook](https://github.com/lerocha/chinook-database/blob/master/ChinookDatabase/DataSources/Chinook_PostgreSql.sql): распознаны все 59 клиентов и 8 сотрудников, их контактные данные относятся к исходному демонстрационному набору. [Автор Chinook](https://github.com/lerocha/chinook-database#sample-data) прямо указывает вымышленные имена и специально созданные контактные значения; адреса могут обозначать существующие места. Поэтому безопасность установлена по происхождению, а не только по имени базы.

В историческом импорте 39 строковых значений соответствуют исходному UTF-8, интерпретированному через Windows-1251. При сверке отдельно учтены этот обратимый эффект, один конечный пробел в городе и 16 представлений дат. Это не побайтовое равенство SQL двух версий. Исходный дамп и результаты лабораторной сохранены без исправления значений; содержание всех 11 таблиц даёт исходные 15 607 строк. Новые реальные контакты в набор не добавлялись.

<details>
<summary>Уведомление о лицензии исходного Chinook</summary>

Дамп содержит данные Chinook. Прилагается уведомление [исходного проекта](https://github.com/lerocha/chinook-database/blob/master/LICENSE.md), допускающего распространение при сохранении этого текста:

```text
Copyright (c) 2008-2024 Luis Rocha

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.

IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```

</details>

## 5. Удаление исходной базы

На скриншоте [screenshots/06_chinook_deleted.png](screenshots/06_chinook_deleted.png) в дереве подключений DBeaver видны базы `eshop`, `postgres`, `template0` и `template1`; базы `chinook` в списке нет. Это подтверждает, что на момент создания скриншота база `chinook` была удалена.

## 6. Восстановление и проверка результата

На скриншоте [screenshots/07_chinook_restored_checks.png](screenshots/07_chinook_restored_checks.png) показан повторный запрос подсчёта строк по 11 таблицам. Полученные значения совпадают с исходными: 347, 275, 59, 8, 25, 412, 2 240, 5, 18, 8 715 и 3 503 соответственно. Сумма — 15 607 строк.

Таким образом, в переданном комплекте имеется подтверждение повторного получения исходного количества строк после этапа удаления базы. 

## 7. ER-диаграмма

В комплекте представлены:

- `chinook_erd_dbeaver.png` — диаграмма, экспортированная из DBeaver;
- `lab_01_erd.mermaid` — исходный текст диаграммы Mermaid;
- `lab_01_erd.png` — визуализация Mermaid.

Диаграмма отражает связи между артистами, альбомами, треками, жанрами, типами носителей, плейлистами, клиентами, сотрудниками, счетами и строками счетов. В частности, `playlist_track` реализует связь многие-ко-многим между `playlist` и `track`; `invoice_line` связывает `invoice` и `track`.



### Диаграмма Mermaid

```mermaid
erDiagram
    artist {
        int artist_id PK
        varchar name
    }
    album {
        int album_id PK
        varchar title
        int artist_id FK
    }
    track {
        int track_id PK
        varchar name
        int album_id FK
        int media_type_id FK
        int genre_id FK
        varchar composer
        int milliseconds
        int bytes
        numeric unit_price
    }
    genre {
        int genre_id PK
        varchar name
    }
    media_type {
        int media_type_id PK
        varchar name
    }
    playlist {
        int playlist_id PK
        varchar name
    }
    playlist_track {
        int playlist_id PK, FK
        int track_id PK, FK
    }
    employee {
        int employee_id PK
        varchar last_name
        varchar first_name
        varchar title
        int reports_to FK
        timestamp birth_date
        timestamp hire_date
        varchar address
        varchar city
        varchar state
        varchar country
        varchar postal_code
        varchar phone
        varchar fax
        varchar email
    }
    customer {
        int customer_id PK
        varchar first_name
        varchar last_name
        varchar company
        varchar address
        varchar city
        varchar state
        varchar country
        varchar postal_code
        varchar phone
        varchar fax
        varchar email
        int support_rep_id FK
    }
    invoice {
        int invoice_id PK
        int customer_id FK
        timestamp invoice_date
        varchar billing_address
        varchar billing_city
        varchar billing_state
        varchar billing_country
        varchar billing_postal_code
        numeric total
    }
    invoice_line {
        int invoice_line_id PK
        int invoice_id FK
        int track_id FK
        numeric unit_price
        int quantity
    }

    artist ||--o{ album : has
    album |o--o{ track : contains
    media_type ||--o{ track : classifies
    genre |o--o{ track : classifies
    employee o|--o{ employee : manages
    employee |o--o{ customer : supports
    customer ||--o{ invoice : places
    invoice ||--o{ invoice_line : contains
    track ||--o{ invoice_line : appears_in
    playlist ||--o{ playlist_track : contains
    track ||--o{ playlist_track : included_in
```


В Mermaid необязательность album_id, genre_id и support_rep_id указана по NULL-допустимости исходного SQL-дампа; FK не требует наличия хотя бы одной дочерней строки. Исходные PNG сохранены как исторические визуализации без ретуши; точное описание обязательности связей — в редактируемой Mermaid выше.

## 8. Вывод

В ходе лабораторной работы была подготовлена среда PostgreSQL 17.11 и DBeaver Community 26.2.0. Подключение к локальному серверу подтверждено выполнением SQL-запроса. В базе Chinook обнаружено 11 таблиц и 15 607 строк; отдельно проверены распределение строк по таблицам и список внешних ключей.

В комплекте имеется Plain SQL-дамп размером 421 506 байт. Скриншот дерева DBeaver подтверждает отсутствие базы `chinook` после удаления. После этапа восстановления повторный подсчёт показал те же количества строк во всех 11 таблицах и итоговые 15 607 строк. ER-диаграмма представлена в форматах DBeaver PNG и Mermaid.

**Результат:** по представленным материалам выполнены основные пункты чек-листа лабораторной №1. 
## 9. Приложения

- [Plain SQL-дамп](backup/dump-chinook-202611251752.sql).
- [SQL проверки](sql/lab_01_checks.sql).
- [Mermaid ERD](lab_01_erd.mermaid), [визуализация Mermaid](lab_01_erd.png), [ERD DBeaver](chinook_erd_dbeaver.png).
- [Скриншоты этапов](screenshots/).

## Оригинальный чек-лист преподавателя

- [x] PostgreSQL установлен, экземпляр запущен.
- [x] DBeaver установлен, соединение с локальным сервером работает.
- [x] База `chinook` создана скриптом, таблицы и данные на месте.
- [x] Создан файл резервной копии (`.sql`).
- [x] База `chinook` удалена.
- [x] База `chinook` восстановлена из копии; данные совпадают с исходными.
- [x] ERD схемы `chinook` построена (Mermaid или DBeaver).

Пункты подтверждены историческими результатами и приложенными доказательствами этой лабораторной; опасные эксперименты при подготовке сдаваемой копии не повторялись.
