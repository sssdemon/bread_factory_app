from datetime import datetime
from flask_sqlalchemy import SQLAlchemy
from werkzeug.security import generate_password_hash, check_password_hash

db = SQLAlchemy()


class Role(db.Model):
    __tablename__ = "roles"

    role_id = db.Column(db.Integer, primary_key=True)
    role_name = db.Column(db.String(30), unique=True, nullable=False)
    description = db.Column(db.String(200))

    users = db.relationship("User", backref="role", lazy=True)


class User(db.Model):
    __tablename__ = "users"

    user_id = db.Column(db.Integer, primary_key=True)
    username = db.Column(db.String(50), unique=True, nullable=False)
    password_hash = db.Column(db.String(255), nullable=False)
    full_name = db.Column(db.String(100), nullable=False)
    role_id = db.Column(db.Integer, db.ForeignKey("roles.role_id"), nullable=False)
    created_at = db.Column(db.DateTime, default=datetime.utcnow, nullable=False)

    def set_password(self, raw_password: str) -> None:
        self.password_hash = generate_password_hash(raw_password)

    def check_password(self, raw_password: str) -> bool:
        return check_password_hash(self.password_hash, raw_password)


def init_default_passwords() -> None:
    """При первом запуске заменяет временный хеш на безопасный хеш пароля."""
    defaults = {
        "admin": "admin123",
        "tech": "tech123",
        "finance": "finance123",
    }
    changed = False
    for uname, pwd in defaults.items():
        user = User.query.filter_by(username=uname).first()
        if user and user.password_hash == "temp_init_hash":
            user.set_password(pwd)
            changed = True
    if changed:
        db.session.commit()
        