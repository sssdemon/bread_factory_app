# Хлебный завод — ИС учёта производства

Веб-приложение для учёта производственных партий, выпуска продукции, складских остатков сырья и финансовых показателей хлебного завода (НИУ «МЭИ», расчётное задание, вариант 18).

## Технологический стек
* **Backend:** Python, Flask, Jinja2
* **База данных:** PostgreSQL 18 (с расширением `plpython3u`)
* **Доступ к БД:**
  * **ORM (`Flask-SQLAlchemy`)** — авторизация, управление пользователями и ролями (`users`, `roles`);
  * **DB-API (`psycopg2`)** — работа с бизнес-данными строго через хранимые процедуры (`CALL sp_...`), функции и представления (`VIEW`).
* **Безопасность:** хеширование паролей (`werkzeug.security`), параметры подключения в `.env`, отдельная ограниченная роль PostgreSQL `bread_app` без прав суперпользователя, параметризованные запросы.

## Роли пользователей
| Роль | Тестовый логин / пароль | Возможности |
| :--- | :--- | :--- |
| **Администратор** | `admin` / `admin123` | Полный доступ: выпуск, партии, продукция, склад, финансы, сотрудники, пользователи |
| **Технолог** | `tech` / `tech123` | Партии, фиксация брака, выпуск (`v_production_tech` без цен и клиентов), каталог продукции, склад |
| **Финансовый менеджер** | `finance` / `finance123` | Финансовая сводка по периодам, корректировка окладов по рентабельности, просмотр выпуска, каталога и поставок |

## Архитектура базы данных
* **8 связанных таблиц в 3НФ:** `roles`, `users`, `employee`, `product`, `batch`, `production`, `defect_loss`, `raw_material_supply` (+ 9 индексов).
* **10 представлений (`VIEW`):** раздельные представления под роли (`v_production_admin`, `v_production_finance`, `v_production_tech`), складские остатки (`v_stock_summary`), помесячная динамика (`v_finance_monthly`) и справочники.
* **8 функций:** скалярные, табличные с фильтрацией по периоду и функция рекомендаций по партиям на `LANGUAGE plpython3u`.
* **15 хранимых процедур CRUD** и **8 триггеров** (по одному на каждую таблицу).

## Интерфейс
<img width="1892" height="892" alt="image" src="https://github.com/user-attachments/assets/2db9a112-81db-4a36-ba73-eb71e66d69ff" />
<img width="1897" height="826" alt="image" src="https://github.com/user-attachments/assets/f1a2a83c-1510-4435-aa22-83b76c33ee25" />
<img width="1808" height="896" alt="image" src="https://github.com/user-attachments/assets/0362cea1-19fd-4424-8a8a-fae0d8ebce4f" />
<img width="1856" height="897" alt="image" src="https://github.com/user-attachments/assets/fb645f41-f7e7-43e6-afca-c54caeb78f72" />
<img width="1730" height="912" alt="image" src="https://github.com/user-attachments/assets/3c25a351-dbff-43da-b57e-0f5f486f5ae9" />
<img width="1685" height="872" alt="image" src="https://github.com/user-attachments/assets/65c23034-7bfc-473d-9a49-d8496a73c2d6" />
<img width="1765" height="891" alt="image" src="https://github.com/user-attachments/assets/1460f113-abbc-4c15-ba68-630e27703bdc" />
<img width="1857" height="907" alt="image" src="https://github.com/user-attachments/assets/eaedd798-da6d-40c1-9b2d-d61e26f0f78e" />
<img width="1792" height="901" alt="image" src="https://github.com/user-attachments/assets/d05f2a5e-7811-4055-b132-0afe95771c18" />
<img width="1885" height="907" alt="image" src="https://github.com/user-attachments/assets/3c7d282c-dbe5-441d-bef3-101cf2a95c87" />
<img width="1860" height="900" alt="image" src="https://github.com/user-attachments/assets/03ddeb8b-38e2-4ed0-92b5-6e3b9e324cfb" />













