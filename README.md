# Система управления грузовым автопарком
## Курсовая работа — Вариант 22 (Грузовик)
**Студент:** Уваров Максим, группа БИВТ-24-4

---

## Структура проекта

```
БИВТ-24-4_УваровМА_22_ТрукФлит/
├── DB/                        # Инструкции по развёртыванию БД
│   └── init.sql               # SQL-скрипт инициализации
├── Documents/
│   └── Documents.docx         # Пояснительная записка по ГОСТ 7.32-2017
└── Source/
    ├── backend/               # Серверная часть (NestJS)
    └── frontend/              # Клиентская часть (React)
```

---

## Технологический стек

| Компонент       | Технология             | Версия  |
|-----------------|------------------------|---------|
| Серверная часть | NestJS                 | 10.x    |
| СУБД            | PostgreSQL             | 15.x    |
| ORM             | TypeORM                | 0.3.x   |
| Клиентская часть| React                  | 18.x    |
| Аутентификация  | Passport.js + JWT      | —       |
| Валидация       | class-validator        | 0.14.x  |
| HTTP-клиент     | Axios                  | 1.5.x   |

---

## Запуск проекта

### 1. База данных (PostgreSQL)

```bash
# Создать БД
createdb truck_fleet

# Применить начальные данные
psql -d truck_fleet -f DB/init.sql
```

### 2. Серверная часть

```bash
cd Source/backend

# Скопировать файл окружения
cp .env.example .env
# Отредактировать .env — указать данные подключения к БД

# Установить зависимости
npm install

# Запустить в режиме разработки
npm run start:dev
# Сервер запустится на http://localhost:3001/api
```

### 3. Клиентская часть

```bash
cd Source/frontend
npm install
npm start
# Приложение откроется на http://localhost:3000
```

---

## Тестовые данные для входа

После выполнения init.sql доступны следующие учётные записи:

| Email                  | Пароль   | Роль          |
|------------------------|----------|---------------|
| admin@fleet.ru         | admin123 | Администратор |
| manager@fleet.ru       | pass123  | Менеджер      |
| dispatcher@fleet.ru    | pass123  | Диспетчер     |

---

## API эндпоинты (основные)

```
POST   /api/auth/login        — Вход в систему
GET    /api/users             — Список пользователей
GET    /api/users/:id         — Пользователь по ID
POST   /api/users             — Создать пользователя
GET    /api/trucks            — Список грузовиков
POST   /api/trucks            — Добавить грузовик
GET    /api/drivers           — Список водителей
POST   /api/drivers           — Добавить водителя
GET    /api/trips             — Список рейсов
POST   /api/trips             — Создать рейс
GET    /api/maintenance       — Записи ТО
POST   /api/maintenance       — Добавить запись ТО
```

---

## Git репозиторий

https://github.com/uvarovmaksim/truck-fleet-system
