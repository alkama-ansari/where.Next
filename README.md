# whereNxt — AI-Powered India Travel Discovery & Itinerary Planner

**whereNxt** is a full-stack travel recommendation and itinerary planning web application focused on destinations across India. Given a traveler's origin city, budget (in INR), group size, duration, interests, pace, transport, and stay style, it generates tailored destination recommendations with day-by-day itineraries, detailed cost breakdowns, and verified landmark photography with full Wikimedia Commons attribution.

---

## Table of Contents

- [How It Works](#how-it-works)
  - [End-to-End Request Lifecycle](#end-to-end-request-lifecycle)
  - [AI Recommendations & Curated Fallback](#ai-recommendations--curated-fallback)
  - [Relevance-Aware Image Resolution & Proxy](#relevance-aware-image-resolution--proxy)
  - [Frontend Architecture](#frontend-architecture)
- [Tech Stack](#tech-stack)
- [Project Structure](#project-structure)
- [API Reference](#api-reference)
- [Configuration](#configuration)
- [Getting Started](#getting-started)
  - [Prerequisites](#prerequisites)
  - [Run Backend & Frontend Locally](#run-backend--frontend-locally)
  - [Run with Docker / Docker Compose](#run-with-docker--docker-compose)
- [Running Tests](#running-tests)

---

## How It Works

whereNxt pairs a **Spring Boot 3 (Java 17)** backend with a **React 19 + Vite + Tailwind CSS v4** frontend (plus a standalone static HTML/CSS/JS UI bundled inside the Spring Boot JAR for single-container deployments).

### End-to-End Request Lifecycle

```mermaid
flowchart LR
    UI["Frontend UI\n(React/Vite or Static HTML)"] -->|POST /api/recommendations| RC["RecommendationController\n(Bean Validation)"]
    RC --> RS["RecommendationService"]
    RS -->|1. Generate destinations| GS["GeminiService"]
    GS -->|Live API call| Gemini["Google Gemini API"]
    GS -.->|Missing key / error fallback| Catalog["Curated 23-Destination\nIndia Catalog"]
    RS -->|2. Fetch landmark photos| WCS["WikimediaCommonsService"]
    WCS -->|MediaWiki search| Wikimedia["Wikimedia Commons API"]
    WCS -.->|Fallback| SVG["Curated URLs / Neutral SVG"]
    RS -->|3. Merge & format INR costs| RC
    RC -->|RecommendationResponse JSON| UI
    UI -.->|On image load failure| Proxy["GET /api/images/proxy"]
    Proxy --> WCS
```

1. **User Input & Validation**:
   - In the 3-step planner (or quick-search bar), the user enters their starting city, optional destination preference, travel dates/season, budget (`₹5,000`–`₹1,00,00,000`, group or per-person), traveler count (`1–50`), trip length (`1–60` days), interests, pace, transport preference, stay style, companion type, and special notes.
   - `RecommendationController` validates the payload via Jakarta Bean Validation (`RecommendationRequest`). Validation or upstream errors are formatted consistently by `GlobalExceptionHandler` into `ErrorResponse` JSON (with automatic secret/key scrubbing).

2. **AI Recommendation Generation (`GeminiService`)**:
   - `RecommendationService` delegates to `GeminiService` to produce 3 distinct Indian destination recommendations tailored to all traveler preferences.

3. **Cost Normalization & Itinerary Formatting (`RecommendationService`)**:
   - Computes per-person estimates (`CostRangeDto` with `low`, `typical`, and `high`) if not returned by the model, formats total cost in Indian Rupees (`en-IN` locale), calculates a 4-segment percentage bar (`[transport, food, stay, activities]`), and normalizes each day-by-day itinerary into `[day, title, detail]` entries.

4. **Photo Enrichment (`WikimediaCommonsService`)**:
   - Each destination is paired with a unique photograph and attribution metadata (`artist`, `license`, `licenseUrl`, `sourcePageUrl`) while tracking already-used URLs in the batch so no two cards share the same photo.

5. **Interactive Exploration on the Frontend**:
   - Users can filter results (`All matches`, `Under ₹30k`, `3–5 days`, `Hidden gems`), live-search or trigger an AI quick-search, sort by `Best match` or `Lowest cost`, inspect the 8-part INR cost breakdown table, expand day-by-day plans, view Wikimedia photo credits, and pin up to 3 destinations in the comparison drawer.

---

### AI Recommendations & Curated Fallback

`GeminiService` is designed to stay reliable even when an API key is absent, rate-limited, or temporarily unreachable:

- **Structured Prompting**: `buildPrompt` instructs the Gemini `generateContent` endpoint (`/v1beta/models/{model}:generateContent`) to return strict JSON containing `place`, `state`, `match` (82–98), `recommendedDuration`, `summary`, `tags`, `activities`, `travelTips`, 8-part INR `costEstimates`, `dayByDayItinerary`, `assumptions`, and `uncertaintyMarkers`.
- **Resilient Retries vs. Fail-Fast**:
  - **Transient errors** (`429`, `500`, `502`, `503`, `504`, or network timeouts via `ResourceAccessException`) trigger up to **2 retries** (3 total attempts) using exponential backoff (`1000ms`, `2000ms`) with random jitter (`0–400ms`), honoring `Retry-After` headers when present.
  - **Permanent client errors** (`400`, `401`, `403`, `404`) fail fast with no retries.
- **Graceful Curated Fallback**:
  - If `GEMINI_API_KEY` is unconfigured or live calls fail/return empty results, `generateCuratedFallback` scores a built-in catalog of **23 Indian destinations** (e.g., Goa, Manali, Rishikesh, Jaipur, Alappuzha, Udaipur, Munnar, Hampi, Varanasi, Gokarna, Coorg, Amritsar, Darjeeling, Meghalaya, Agra, Srinagar, Ladakh, Ooty, Pondicherry, Shimla, Jaisalmer, Jabalpur, Pachmarhi).
  - Scoring weights explicit destination preferences (`+1000`), keyword matches in notes/queries (beaches, mountains, temples, palaces, desert, lakes, food), interest tag overlaps (`+40` per match), and penalizes recommending the user's own starting city (`-500`) unless explicitly requested.
  - Cost categories are dynamically scaled to the user's stated budget, and the response explicitly sets `fallback: true`, `source: "CURATED_FALLBACK"` (vs. `"GEMINI_LIVE"`), and `fallbackReason` so the UI displays a transparent notice banner.

---

### Relevance-Aware Image Resolution & Proxy

`WikimediaCommonsService` avoids generic or mismatched stock photos via a 6-tier lookup strategy:

1. **Tier 1 — Destination Landmark Search**: Queries Wikimedia Commons (`action=query&generator=search&gsrnamespace=6`) using curated landmark keywords for 40+ Indian destinations (`DESTINATION_LANDMARKS`, e.g., *Hawa Mahal* for Jaipur, *Stone Chariot* for Hampi) and activity keywords with `filetype:bitmap`.
2. **Tier 2 — Place + State Search**: Searches `<place> <state> landmark filetype:bitmap`.
3. **Tier 3 — Place Search**: Searches `<place> landmark filetype:bitmap`.
4. **Relevance Filtering (`isRelevantImage`)**: Rejects `.svg` files, flags, locator maps, coats of arms, emblems, logos, and diagrams. Also prevents iconic cross-city bleed (e.g., Taj Mahal results are excluded for non-Agra destinations; Dhuandhar/Bhedaghat results are excluded for non-Jabalpur/Bhedaghat destinations) and skips URLs already assigned in the current response.
5. **Tiers 4 & 5 — Curated Verified Fallbacks**: Uses pre-verified Wikimedia Commons URLs with full artist and Creative Commons/Public Domain metadata (`CURATED_FALLBACKS`).
6. **Tier 6 — Neutral SVG Data URI**: Generates a clean destination-specific SVG artwork placeholder (`generateNeutralPlaceholder`) rather than showing an unrelated image.

**Client-Side Fallback + Server Proxy**:
- `cleanWikimediaImageUrl` normalizes `thumb.wikimedia.org` URLs to `upload.wikimedia.org` and strips tracking query parameters.
- If a browser blocks or fails to load an image directly (due to CORS, network rules, or extensions), the `TravelImage` component automatically retries via `/api/images/proxy?url=...` (restricted to `wikimedia.org` / `wikipedia.org` domains with a 7-day public `Cache-Control` header) before falling back to an SVG placeholder.

---

### Frontend Architecture

The repository includes two frontend entrypoints that share the same `/api/*` backend contract:

- **React + Vite + Tailwind CSS v4 (`src/App.tsx`, `src/main.tsx`, `src/index.css`)**:
  - Runs on Vite dev server (default port `8443`) and proxies `/api` requests to `http://localhost:8080` via `vite.config.ts`.
  - Uses race-condition protection (`activeRequestRef`) to discard stale responses if the user submits multiple searches.
  - Ships with initial curated destinations (`initialDestinations`) so the page is immediately interactive on first paint.
- **Bundled Static UI (`src/main/resources/static/index.html`, `app.css`)**:
  - Served directly by Spring Boot (`WebConfig`) on port `8080`, providing a backend health indicator badge (`/api/health`), trip planner form, cost breakdown tables, and itinerary cards without requiring Node.js in production containers.

---

## Tech Stack

| Layer | Technology |
| --- | --- |
| **Backend** | Java 17, Spring Boot 3.3.4 (`spring-boot-starter-web`, `spring-boot-starter-validation`), Jackson, `RestTemplate` |
| **AI Integration** | Google Gemini REST API (`generativelanguage.googleapis.com`) |
| **Media & Attribution** | Wikimedia Commons MediaWiki API (`commons.wikimedia.org/w/api.php`) |
| **Frontend (Dev / SPA)** | React 19, TypeScript 5.7, Vite 8, Tailwind CSS v4, `oxfmt` |
| **Frontend (Bundled)** | Vanilla HTML/CSS/JS served from `classpath:/static/` |
| **Testing** | JUnit 5, Mockito, AssertJ, Spring Boot Test (`MockMvc`) |
| **Containerization** | Multi-stage Docker (`maven:3.9.9-eclipse-temurin-17-alpine` -> `eclipse-temurin:17-jre-alpine`), Docker Compose |

---

## Project Structure

```text
.
├── Dockerfile                          # Multi-stage Maven build + non-root JRE 17 runtime
├── docker-compose.yml                  # Container service on port 8080 with healthcheck
├── pom.xml                             # Spring Boot 3.3.4 / Java 17 Maven configuration
├── package.json                        # React 19 + Vite 8 + Tailwind CSS v4 frontend scripts
├── vite.config.ts                      # Vite config with /api -> localhost:8080 proxy
├── index.html                          # Vite HTML entrypoint
└── src
    ├── App.tsx                         # Main React SPA (planner, filters, cards, comparison drawer)
    ├── index.css                       # Global styles and Tailwind CSS v4 import
    ├── main.tsx                        # React DOM mount
    ├── main
    │   ├── java/com/wherenxt
    │   │   ├── WhereNxtApplication.java
    │   │   ├── config/                 # GeminiProperties, WikimediaProperties, RestClientConfig, WebConfig
    │   │   ├── controller/             # HealthController, RecommendationController, ImageController
    │   │   ├── dto/                    # Request/Response DTOs, Gemini & Wikimedia API models
    │   │   ├── exception/              # Custom exceptions & GlobalExceptionHandler
    │   │   └── service/                # RecommendationService, GeminiService, WikimediaCommonsService
    │   └── resources
    │       ├── application.properties  # Server, Gemini, Wikimedia, and logging properties
    │       └── static/                 # Standalone static UI (index.html, app.css, favicon.svg)
    └── test/java/com/wherenxt
        ├── controller/                 # HealthControllerTest, ImageControllerTest, RecommendationControllerTest
        └── service/                    # GeminiServiceTest, RecommendationServiceTest, WikimediaCommonsServiceTest
```

---

## API Reference

### `GET /api/health`

Checks backend availability and whether a Gemini API key is configured.

**Example Response (`200 OK`)**:
```json
{
  "status": "UP",
  "service": "whereNxt-backend",
  "timestamp": "2026-12-05T04:38:27.000Z",
  "geminiConfigured": true,
  "version": "1.0.0"
}
```

### `POST /api/recommendations`

Generates 3 tailored Indian travel destination recommendations with cost estimates, itineraries, and Wikimedia photography.

**Request Body**:
```json
{
  "startingCity": "Bengaluru",
  "budget": 45000,
  "groupBudget": true,
  "travelers": 2,
  "tripLengthDays": 5,
  "interests": ["Heritage", "Culinary"],
  "pace": "Balanced",
  "transport": "Train + local",
  "stayStyle": "Boutique hotels",
  "companion": "Partner",
  "destinationPreference": "",
  "travelDates": "Upcoming season",
  "notes": "Vegetarian food preferred"
}
```

**Validation Constraints (`RecommendationRequest`)**:
- `startingCity`: required, non-blank
- `budget`: required, `5000` to `10000000`
- `travelers`: required, `1` to `50`
- `tripLengthDays`: required, `1` to `60`
- `interests`: required, non-empty list
- `notes` <= 500 chars, `destinationPreference` <= 200 chars, `travelDates` <= 100 chars

**Response Fields (`RecommendationResponse`)**:
- Top-level trip summary (`startingCity`, `tripLengthDays`, `travelers`, `totalBudget`, `budgetPerPerson`, `currency`: `"INR"`, `generatedAt`)
- `source`: `"GEMINI_LIVE"` or `"CURATED_FALLBACK"` (`fallback` boolean and `fallbackReason`)
- `destinations[]`: `place`, `state`, `match`, `duration`, `cost` (formatted INR), `costNum`, `costs` (4-segment `%` array), `costEstimates` (low/typical/high across 6 categories + `total` + `perPerson`), `itinerary`, `activities`, `travelTips`, `assumptions`, `uncertaintyMarkers`, `image`, `credit`, `license`, `licenseUrl`, `sourceUrl`, and `imageMetadata`.

### `GET /api/images`

Searches Wikimedia Commons for travel photos (`limit` clamped between `1` and `10`, default `5`), falling back to curated images or a neutral SVG placeholder if no match is found.

```text
GET /api/images?query=Hampi+Stone+Chariot&limit=5
```

### `GET /api/images/proxy`

Proxies a Wikimedia Commons or Wikipedia image URL server-side with a compliant `User-Agent` header and `Cache-Control: public, max-age=604800`, returning a neutral SVG if retrieval fails. Rejects non-Wikimedia/Wikipedia URLs with `400 Bad Request`.

```text
GET /api/images/proxy?url=https://upload.wikimedia.org/...
```

---

## Configuration

Backend settings live in [`src/main/resources/application.properties`](src/main/resources/application.properties):

| Property | Environment Variable | Default | Description |
| --- | --- | --- | --- |
| `server.port` | `SERVER_PORT` | `8080` | Spring Boot HTTP port |
| `gemini.api.key` | `GEMINI_API_KEY` | `XXXXX` | Google Gemini API key (uses curated fallback if unset/invalid) |
| `gemini.api.base-url` | — | `https://generativelanguage.googleapis.com` | Gemini API base URL |
| `gemini.api.model` | — | `gemini-3.5-flash` | Gemini model identifier |
| `gemini.api.timeout-seconds` | — | `30` | HTTP timeout for Gemini requests |
| `wikimedia.api.base-url` | — | `https://commons.wikimedia.org/w/api.php` | MediaWiki API endpoint |
| `wikimedia.api.user-agent` | — | `whereNxt-TravelApp/1.0 (...)` | Required Wikimedia API User-Agent |
| `wikimedia.api.timeout-seconds` | — | `10` | HTTP timeout for Wikimedia requests |
| `wikimedia.api.default-thumbnail-width` | — | `800` | Thumbnail width requested from Wikimedia |

---

## Getting Started

### Prerequisites

- **Java 17** and **Maven 3.9+** (for backend build/run)
- **Node.js 22** and **pnpm 10+** (optional, for the React/Vite development server; versions specified in `.mise.toml`)
- **Google Gemini API Key** (optional — the app works without one using its curated fallback catalog)

### Run Backend & Frontend Locally

1. **Start the Spring Boot backend** (port `8080`):
   ```bash
   export GEMINI_API_KEY="your-gemini-api-key"
   mvn spring-boot:run
   ```
   *(On Windows PowerShell: `$env:GEMINI_API_KEY="your-gemini-api-key"; mvn spring-boot:run`)*

   Once running, the bundled static UI is immediately available at `http://localhost:8080`, and the REST API is live under `http://localhost:8080/api`.

2. **Start the React + Vite frontend** (optional, for Vite HMR development on port `8443`):
   ```bash
   pnpm install
   pnpm dev
   ```
   Open `http://localhost:8443`. All `/api/*` calls are automatically proxied to `http://localhost:8080`.

   Other frontend scripts in `package.json`:
   - `pnpm build` — Build production React bundle into `dist/`
   - `pnpm preview` — Preview production React build
   - `pnpm format` — Format code with `oxfmt`

### Run with Docker / Docker Compose

Build and start the containerized Spring Boot application using `docker-compose.yml`:

```bash
GEMINI_API_KEY="your-gemini-api-key" docker compose up --build
```

The multi-stage `Dockerfile` compiles the Maven artifact (`target/app.jar`) and runs it on `eclipse-temurin:17-jre-alpine` as an unprivileged `appuser` with container-aware JVM memory flags (`-XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0`) and a `/api/health` healthcheck. Access the app at `http://localhost:8080`.

---

## Running Tests

Run the backend unit and controller test suite with Maven:

```bash
mvn test
```

The test suite under `src/test/java/com/wherenxt/` covers:
- `HealthControllerTest`, `RecommendationControllerTest`, `ImageControllerTest`
- `GeminiServiceTest`, `RecommendationServiceTest`, `WikimediaCommonsServiceTest`
