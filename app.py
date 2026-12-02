import calendar
import os
from datetime import date
from functools import wraps
from urllib.parse import quote_plus

import psycopg2
from dotenv import load_dotenv
from flask import Flask, render_template, request, redirect, url_for, session, flash

from models import db, Role, User, init_default_passwords
from db import fetch_all, fetch_scalar, call_procedure

load_dotenv()

app = Flask(__name__)
app.secret_key = os.getenv("SECRET_KEY", "dev_secret_key")

db_user = quote_plus(os.getenv("DB_USER", "postgres"))
db_pass = quote_plus(os.getenv("DB_PASSWORD", ""))
db_host = os.getenv("DB_HOST", "127.0.0.1")
db_port = os.getenv("DB_PORT", "5432")
db_name = os.getenv("DB_NAME", "bread_factory_rz")

app.config["SQLALCHEMY_DATABASE_URI"] = (
    f"postgresql+psycopg2://{db_user}:{db_pass}@{db_host}:{db_port}/{db_name}"
)
app.config["SQLALCHEMY_TRACK_MODIFICATIONS"] = False

db.init_app(app)

with app.app_context():
    init_default_passwords()

ROLE_LABELS = {
    "admin": "Администратор",
    "technologist": "Технолог",
    "finance": "Финансовый менеджер",
}

RU_MONTHS = {
    1: "Январь", 2: "Февраль", 3: "Март", 4: "Апрель",
    5: "Май", 6: "Июнь", 7: "Июль", 8: "Август",
    9: "Сентябрь", 10: "Октябрь", 11: "Ноябрь", 12: "Декабрь",
}


@app.context_processor
def inject_helpers():
    def format_ym(ym: str) -> str:
        try:
            y, m = ym.split("-")
            return f"{RU_MONTHS[int(m)]} {y}"
        except Exception:
            return ym
    return {"ROLE_LABELS": ROLE_LABELS, "format_ym": format_ym}


def extract_pg_error(err: Exception) -> str:
    """Переводит системные ошибки PostgreSQL на русский, сохраняя сообщения наших триггеров."""
    if isinstance(err, psycopg2.Error):
        code = getattr(err, "pgcode", None)
        if code == "P0001" and getattr(err, "diag", None) and err.diag.message_primary:
            return err.diag.message_primary
        messages = {
            "23505": "Такая запись уже существует (нарушение уникальности — проверьте номер партии, название или дубликат продукции в партии).",
            "23503": "Невозможно выполнить операцию: запись связана с другими таблицами (сначала удалите связанные записи).",
            "23514": "Введены некорректные данные (проверьте даты, цену, объём или номер смены).",
            "23502": "Не заполнено одно из обязательных полей.",
            "22P02": "Неверный формат числа или даты.",
            "22001": "Введённый текст слишком длинный для этого поля.",
        }
        if code in messages:
            return messages[code]
        return "Ошибка базы данных при выполнении операции."
    if isinstance(err, ValueError):
        return str(err) if any("а" <= ch.lower() <= "я" for ch in str(err)) else "Введите корректные числовые значения."
    return "Произошла ошибка при обработке запроса."


def login_required(f):
    @wraps(f)
    def wrapper(*args, **kwargs):
        if "user_id" not in session:
            return redirect(url_for("login"))
        return f(*args, **kwargs)
    return wrapper


def admin_required(f):
    @wraps(f)
    def wrapper(*args, **kwargs):
        if "user_id" not in session:
            return redirect(url_for("login"))
        if session.get("role") != "admin":
            flash("Доступ запрещён: раздел только для администратора.", "error")
            return redirect(url_for("dashboard"))
        return f(*args, **kwargs)
    return wrapper


def finance_access_required(f):
    @wraps(f)
    def wrapper(*args, **kwargs):
        if "user_id" not in session:
            return redirect(url_for("login"))
        if session.get("role") not in ("admin", "finance"):
            flash("Доступ запрещён: раздел только для финансового менеджера и администратора.", "error")
            return redirect(url_for("dashboard"))
        return f(*args, **kwargs)
    return wrapper


def production_write_required(f):
    @wraps(f)
    def wrapper(*args, **kwargs):
        if "user_id" not in session:
            return redirect(url_for("login"))
        if session.get("role") not in ("admin", "technologist"):
            flash("У вашей роли доступ только на просмотр этого раздела.", "error")
            return redirect(url_for("finance_page"))
        return f(*args, **kwargs)
    return wrapper


# ==================== АВТОРИЗАЦИЯ (ORM) ====================

@app.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        username = request.form.get("username", "").strip().lower()
        password = request.form.get("password", "")

        user = User.query.filter_by(username=username).first()
        if user and user.check_password(password):
            session["user_id"] = user.user_id
            session["username"] = user.username
            session["full_name"] = user.full_name
            session["role"] = user.role.role_name
            flash(f"Добро пожаловать, {user.full_name}!", "success")
            if user.role.role_name == "finance":
                return redirect(url_for("finance_page"))
            return redirect(url_for("dashboard"))

        flash("Неверный логин или пароль.", "error")

    return render_template("login.html")


@app.route("/logout")
def logout():
    session.clear()
    flash("Вы вышли из системы.", "success")
    return redirect(url_for("login"))


# ==================== ГЛАВНАЯ: ВЫПУСК И АНАЛИТИКА ====================

@app.route("/")
@login_required
def dashboard():
    role = session.get("role")
    if role == "admin":
        productions = fetch_all("SELECT * FROM v_production_admin ORDER BY production_id DESC;")
    elif role == "finance":
        productions = fetch_all("SELECT * FROM v_production_finance ORDER BY production_id DESC;")
    else:
        productions = fetch_all("SELECT * FROM v_production_tech ORDER BY production_id DESC;")

    batches = fetch_all("SELECT * FROM v_batches;")
    products = fetch_all("SELECT * FROM v_products;")
    top_production = fetch_all("SELECT * FROM fn_top_production(%s);", (5,))

    return render_template(
        "dashboard.html",
        productions=productions,
        batches=batches,
        products=products,
        top_production=top_production,
    )


@app.route("/production/add", methods=["POST"])
@production_write_required
def add_production():
    try:
        batch_number = request.form["batch_number"]
        product_id = int(request.form["product_id"])
        raw_qty = int(request.form["raw_material_quantity"])
        order_qty = int(request.form["order_quantity"])
        customer_name = request.form.get("customer_name", "").strip()
        if not customer_name:
            raise ValueError("Укажите клиента-получателя.")

        call_procedure(
            "CALL sp_insert_production(%s, %s, %s, %s, %s, %s);",
            (batch_number, product_id, raw_qty, order_qty, customer_name, session["user_id"]),
        )
        flash("Запись о выпуске продукции добавлена.", "success")
    except Exception as e:
        flash(f"Ошибка: {extract_pg_error(e)}", "error")
    return redirect(url_for("dashboard"))


@app.route("/production/delete/<int:prod_id>", methods=["POST"])
@production_write_required
def delete_production(prod_id):
    try:
        call_procedure("CALL sp_delete_production(%s);", (prod_id,))
        flash("Запись о выпуске удалена.", "success")
    except Exception as e:
        flash(f"Ошибка: {extract_pg_error(e)}", "error")
    return redirect(url_for("dashboard"))


# ==================== ПАРТИИ И ФИКСАЦИЯ БРАКА (БЕЗ ФИНАНСОВЫХ СУММ) ====================

@app.route("/batches")
@production_write_required
def batches_page():
    batches = fetch_all("SELECT * FROM v_batches;")
    employees = fetch_all("SELECT * FROM v_employees;")

    for b in batches:
        b["recommendation"] = fetch_scalar(
            "SELECT fn_py_batch_recommendation(%s, %s);",
            (b["shelf_life_days"], b["quality_status"]),
        )

    defect_batches = [b for b in batches if b["quality_status"] == "Брак"]
    defect_losses = fetch_all("SELECT * FROM v_defect_losses;")

    return render_template(
        "batches.html",
        batches=batches,
        employees=employees,
        defect_batches=defect_batches,
        defect_losses=defect_losses,
    )


@app.route("/batches/add", methods=["POST"])
@production_write_required
def add_batch():
    try:
        call_procedure(
            "CALL sp_insert_batch(%s, %s, %s, %s, %s, %s, %s);",
            (
                request.form["batch_number"].strip(),
                request.form["production_date"],
                request.form["expiry_date"],
                request.form["oven_number"],
                int(request.form["shift_number"]),
                request.form["quality_status"],
                int(request.form["employee_id"]),
            ),
        )
        flash("Партия успешно создана.", "success")
    except Exception as e:
        flash(f"Ошибка: {extract_pg_error(e)}", "error")
    return redirect(url_for("batches_page"))


@app.route("/batches/status", methods=["POST"])
@production_write_required
def update_batch_status():
    try:
        call_procedure(
            "CALL sp_update_batch_status(%s, %s);",
            (request.form["batch_number"], request.form["quality_status"]),
        )
        flash("Статус контроля качества обновлён.", "success")
    except Exception as e:
        flash(f"Ошибка: {extract_pg_error(e)}", "error")
    return redirect(url_for("batches_page"))


@app.route("/batches/delete/<batch_number>", methods=["POST"])
@admin_required
def delete_batch(batch_number):
    try:
        call_procedure("CALL sp_delete_batch(%s);", (batch_number,))
        flash(f"Партия {batch_number} удалена.", "success")
    except Exception as e:
        flash(f"Ошибка: {extract_pg_error(e)}", "error")
    return redirect(url_for("batches_page"))


@app.route("/defects/add", methods=["POST"])
@production_write_required
def add_defect_loss():
    try:
        call_procedure(
            "CALL sp_insert_defect_loss(%s, %s, %s, %s);",
            (
                request.form["batch_number"],
                request.form["raw_material_name"],
                int(request.form["raw_material_quantity"]),
                request.form["reason"].strip(),
            ),
        )
        flash("Списание сырья по браку зафиксировано (убыток рассчитан автоматически в разделе «Финансы»).", "success")
    except Exception as e:
        flash(f"Ошибка: {extract_pg_error(e)}", "error")
    return redirect(url_for("batches_page"))


@app.route("/defects/delete/<int:loss_id>", methods=["POST"])
@admin_required
def delete_defect_loss(loss_id):
    try:
        call_procedure("CALL sp_delete_defect_loss(%s);", (loss_id,))
        flash("Запись о браке удалена.", "success")
    except Exception as e:
        flash(f"Ошибка: {extract_pg_error(e)}", "error")
    return redirect(url_for("batches_page"))


# ==================== СЫРЬЁ И СКЛАД ====================

@app.route("/supplies")
@login_required
def supplies_page():
    stock = fetch_all("SELECT * FROM v_stock_summary;")
    supplies = fetch_all("SELECT * FROM v_supplies;")
    employees = fetch_all("SELECT * FROM v_employees;")
    return render_template("supplies.html", stock=stock, supplies=supplies, employees=employees)


@app.route("/supplies/add", methods=["POST"])
@production_write_required
def add_supply():
    try:
        call_procedure(
            "CALL sp_insert_supply(%s, %s, %s, %s, %s, %s, %s);",
            (
                request.form["material_name"],
                request.form["supplier_name"].strip(),
                int(request.form["quantity_kg"]),
                int(request.form["price_per_kg"]),
                request.form["supply_date"],
                request.form["expiry_date"],
                int(request.form["employee_id"]),
            ),
        )
        flash("Поставка сырья оформлена и зачислена на склад.", "success")
    except Exception as e:
        flash(f"Ошибка: {extract_pg_error(e)}", "error")
    return redirect(url_for("supplies_page"))


@app.route("/supplies/delete/<int:supply_id>", methods=["POST"])
@admin_required
def delete_supply(supply_id):
    try:
        call_procedure("CALL sp_delete_supply(%s);", (supply_id,))
        flash("Запись о поставке удалена.", "success")
    except Exception as e:
        flash(f"Ошибка: {extract_pg_error(e)}", "error")
    return redirect(url_for("supplies_page"))


# ==================== ФИНАНСОВАЯ СВОДКА (АДМИН И ФИНАНСОВЫЙ МЕНЕДЖЕР) ====================

@app.route("/finance")
@finance_access_required
def finance_page():
    period = request.args.get("period", "all")
    ym = request.args.get("ym", "").strip()
    today = date.today()

    date_from = None
    date_to = None
    period_label = "За всё время"

    if period == "year":
        date_from = date(today.year, 1, 1)
        date_to = date(today.year, 12, 31)
        period_label = f"За {today.year} год"
    elif period == "month":
        last_day = calendar.monthrange(today.year, today.month)[1]
        date_from = date(today.year, today.month, 1)
        date_to = date(today.year, today.month, last_day)
        period_label = f"За текущий месяц ({RU_MONTHS[today.month]} {today.year})"
    elif period == "custom" and ym:
        try:
            y, m = map(int, ym.split("-"))
            last_day = calendar.monthrange(y, m)[1]
            date_from = date(y, m, 1)
            date_to = date(y, m, last_day)
            period_label = f"За {RU_MONTHS[m]} {y}"
        except Exception:
            period = "all"

    totals_rows = fetch_all(
        "SELECT * FROM fn_finance_totals_period(%s, %s);", (date_from, date_to)
    )
    totals = totals_rows[0] if totals_rows else {
        "total_revenue": 0, "total_cost": 0, "total_payroll": 0,
        "total_defect_loss": 0, "net_profit": 0, "months_count": 1
    }
    by_product = fetch_all(
        "SELECT * FROM fn_finance_by_product_period(%s, %s);", (date_from, date_to)
    )
    payroll = fetch_all(
        "SELECT * FROM fn_payroll_period(%s, %s);", (date_from, date_to)
    )
    defect_losses = fetch_all(
        "SELECT * FROM fn_defect_losses_period(%s, %s);", (date_from, date_to)
    )
    monthly = fetch_all("SELECT * FROM v_finance_monthly;")

    rev = totals["total_revenue"] or 0
    profitability = round((totals["net_profit"] / rev) * 100, 1) if rev > 0 else 0.0
    bonus_threshold = 12.0
    can_raise_salary = profitability >= bonus_threshold

    return render_template(
        "finance.html",
        totals=totals,
        by_product=by_product,
        payroll=payroll,
        defect_losses=defect_losses,
        monthly=monthly,
        period=period,
        selected_ym=ym,
        period_label=period_label,
        profitability=profitability,
        bonus_threshold=bonus_threshold,
        can_raise_salary=can_raise_salary,
    )


@app.route("/finance/raise_salary", methods=["POST"])
@finance_access_required
def raise_salary():
    period = request.form.get("period", "all")
    ym = request.form.get("ym", "")
    try:
        emp_id = int(request.form["employee_id"])
        percent = int(request.form["percent"])
        call_procedure("CALL sp_adjust_employee_salary(%s, %s);", (emp_id, percent))
        if percent > 0:
            flash(f"Оклад сотрудника повышен на {percent}%. Финансовые показатели пересчитаны.", "success")
        else:
            flash(f"Оклад сотрудника понижен на {abs(percent)}%. Финансовые показатели пересчитаны.", "success")
    except Exception as e:
        flash(f"Ошибка: {extract_pg_error(e)}", "error")
    if period == "custom" and ym:
        return redirect(url_for("finance_page", period="custom", ym=ym))
    return redirect(url_for("finance_page", period=period))


# ==================== СОТРУДНИКИ (ТОЛЬКО АДМИН) ====================

@app.route("/employees")
@admin_required
def employees_page():
    employees = fetch_all("SELECT * FROM v_employees;")
    return render_template("employees.html", employees=employees)


@app.route("/employees/add", methods=["POST"])
@admin_required
def add_employee():
    try:
        call_procedure(
            "CALL sp_insert_employee(%s, %s, %s, %s);",
            (
                request.form["employee_name"].strip(),
                request.form["employee_position"],
                request.form["department_name"],
                int(request.form["salary"]),
            ),
        )
        flash("Сотрудник добавлен.", "success")
    except Exception as e:
        flash(f"Ошибка: {extract_pg_error(e)}", "error")
    return redirect(url_for("employees_page"))


@app.route("/employees/delete/<int:emp_id>", methods=["POST"])
@admin_required
def delete_employee(emp_id):
    try:
        call_procedure("CALL sp_delete_employee(%s);", (emp_id,))
        flash("Сотрудник удалён.", "success")
    except Exception as e:
        flash(f"Ошибка: {extract_pg_error(e)}", "error")
    return redirect(url_for("employees_page"))


# ==================== ПРОДУКЦИЯ ====================

@app.route("/products")
@login_required
def products_page():
    products = fetch_all("SELECT * FROM v_products;")
    return render_template("products.html", products=products)


@app.route("/products/add", methods=["POST"])
@production_write_required
def add_product():
    try:
        call_procedure(
            "CALL sp_insert_product(%s, %s, %s, %s, %s);",
            (
                request.form["product_name"].strip(),
                request.form["product_category"],
                int(request.form["cost_price"]),
                int(request.form["product_price"]),
                request.form["raw_material_name"].strip(),
            ),
        )
        flash("Продукция добавлена в каталог.", "success")
    except Exception as e:
        flash(f"Ошибка: {extract_pg_error(e)}", "error")
    return redirect(url_for("products_page"))


@app.route("/products/delete/<int:prod_id>", methods=["POST"])
@admin_required
def delete_product(prod_id):
    try:
        call_procedure("CALL sp_delete_product(%s);", (prod_id,))
        flash("Позиция удалена из каталога.", "success")
    except Exception as e:
        flash(f"Ошибка: {extract_pg_error(e)}", "error")
    return redirect(url_for("products_page"))


# ==================== ПОЛЬЗОВАТЕЛИ СИСТЕМЫ (ТОЛЬКО АДМИН, ORM) ====================

@app.route("/users", methods=["GET", "POST"])
@admin_required
def users_page():
    if request.method == "POST":
        username = request.form.get("username", "").strip().lower()
        password = request.form.get("password", "")
        full_name = request.form.get("full_name", "").strip()
        role_id = int(request.form["role_id"])

        if not username or len(password) < 4 or not full_name:
            flash("Заполните все поля (пароль минимум 4 символа).", "error")
        elif User.query.filter_by(username=username).first():
            flash("Пользователь с таким логином уже существует.", "error")
        else:
            new_user = User(username=username, full_name=full_name, role_id=role_id)
            new_user.set_password(password)
            db.session.add(new_user)
            db.session.commit()
            flash(f"Пользователь {username} создан.", "success")
        return redirect(url_for("users_page"))

    users = User.query.order_by(User.user_id).all()
    roles = Role.query.order_by(Role.role_id).all()
    return render_template("users.html", users=users, roles=roles)


@app.route("/users/delete/<int:user_id>", methods=["POST"])
@admin_required
def delete_user(user_id):
    if user_id == session.get("user_id"):
        flash("Нельзя удалить собственную учётную запись.", "error")
        return redirect(url_for("users_page"))
    user = User.query.get(user_id)
    if user:
        try:
            db.session.delete(user)
            db.session.commit()
            flash("Пользователь удалён.", "success")
        except Exception:
            db.session.rollback()
            flash("Нельзя удалить пользователя, так как за ним закреплены записи о выпуске продукции.", "error")
    return redirect(url_for("users_page"))


if __name__ == "__main__":
    app.run(debug=True)
    