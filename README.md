# СДВГ-трекер

Local-first трекер задач для людей с СДВГ: разовые задачи с автопереносом и счётчиком переносов,
рутины, дедлайны, стрик и heatmap активности. Клиенты — Web (Vue) и iOS, сервер синхронизации — FastAPI.

- Архитектура: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- План: [docs/ROADMAP.md](docs/ROADMAP.md)
- Общие контракты (схемы, HLC, фикстуры): [shared/README.md](shared/README.md)

## Быстрый старт

Нужны Docker, [uv](https://docs.astral.sh/uv/) и Node 22.

```bash
make up        # создаст .env со случайным токеном и поднимет всё в docker
```

Открыть http://localhost:8420 → «Настройки» → вставить токен (`API_TOKEN` из `.env`) → «Подключить». Наружу публикуется один порт (`PORT` в `.env`): nginx отдаёт веб
и проксирует `/api` на backend. iOS-клиент ходит на тот же адрес.

## iOS

```bash
make ios-open      # открыть проект в Xcode
make ios-install   # собрать, поставить и запустить на подключённом iPhone
make test-ios      # тесты ядра SDVGCore на общих фикстурах
```

- Проект: `ios/SDVGTracker.xcodeproj`, логика — Swift-пакет `ios/SDVGCore` (GRDB, те же правила и протокол).
- На телефоне: в Xcode выбрать свою команду (Signing & Capabilities → Team), при необходимости сменить
  bundle id `com.tirinox.sdvgtracker` и App Group `group.com.tirinox.sdvgtracker` на свои.
- Адрес сервера в приложении — IP компьютера в той же сети: `http://192.168.x.x:8420`
  (в симуляторе работает `http://localhost:8420`). Токен хранится в Keychain.
  `make connect` печатает адрес и токен, проверяет, что сервер отвечает по этому адресу, и кладёт токен
  в буфер обмена (через Universal Clipboard его можно вставить на iPhone).
- Если в глобальном git-конфиге стоит `safe.bareRepository=explicit`, SwiftPM не может скачать GRDB.
  `make ios-open` и цели Makefile переопределяют это только для своих команд.

## Сервер

Прод — https://sdvg.thornode.org: `/srv/sdvg` на `exleader`, git clone этого репозитория, разворачивается
`origin/main`. Порты наружу не публикуются: контейнер `web` подключён к общей сети `edge` с алиасом
`sdvg-web`, а общий Caddy хоста (`/srv/ingress`, сайт `caddy/sites/sdvg.thornode.org.caddy`) держит 80/443,
сертификат и редирект на HTTPS. В серверном `.env` (`chmod 600`) — свой `API_TOKEN` и
`COMPOSE_FILE=docker-compose.yml:docker-compose.prod.yml`, так что `docker compose` и `make` там всегда
в прод-режиме.

```bash
make deploy        # после push в main: git pull на сервере, пересборка, проверка /api/health
make deploy-logs   # логи сервера
make connect-prod  # адрес и токен для клиентов (токен — в буфер обмена)
```

Утренняя заставка iOS — ролики в `video/` (не в git). `make videos` называет новые `.mp4`
`goodmorning-NNN.mp4` и пишет `video/index.json`, `make videos-deploy` заливает папку в `/srv/sdvg/video`,
nginx отдаёт её по `/video/` (публично). Приложение заранее скачивает случайный ролик и показывает его
раз в день при первом запуске утром (выключается в настройках, по умолчанию включено); там же
«Показать случайную заставку».

Backend держит в памяти модель подбора эмодзи (`POST /api/suggest-emoji`, EmbeddingGemma 300M;
лимит контейнера 1 ГБ). Модель скачивается при сборке образа, векторы описаний эмодзи кешируются
в томе рядом с БД. Первый старт после смены модели или описаний пересчитывает векторы: ~12 минут
на одном ядре (пик памяти ~690 МБ), всё это время подсказок нет (`503`), остальное работает.

Бэкап — `/etc/cron.d/sdvg-backup`: `make backup` в 04:10 UTC, снимок SQLite в `/srv/sdvg/backups`,
хранится 14 дней. Данные живут в томе `sdvg_data`.

## Разработка

```bash
make install       # зависимости backend и web, модель подбора эмодзи (~200 МБ, make emoji-model)
make backend-dev   # backend с перезагрузкой на :8421
make web-dev       # Vite на :5173, /api проксируется на :8421
make test          # тесты backend (включая проверку контрактов shared/) и web
make test-live     # web-клиент синхронизации против настоящего backend на временной БД
make seed          # демо-данные на запущенный сервер: ~24 рутины, ~40 задач, история за 4 месяца
make seed-clear    # убрать демо-данные (через синхронизацию — со всех устройств)
make lint          # ruff + vue-tsc
make help          # все команды
```

```
backend/   FastAPI, uv, pytest
web/       Vue 3 + Vite + TypeScript, Dexie (IndexedDB), Vitest
           src/core — HLC, ID, слияние; src/domain — правила; src/db — локальная БД и действия;
           src/sync — клиент /api/sync и триггеры; src/app — модели экранов; src/views — экраны
shared/    JSON Schema, тест-векторы, фикстуры синхронизации и доменной логики
docs/      архитектура и план
```
