# whereNxt — AI Travel Planner for India

**whereNxt** helps travelers discover destinations across India based on their **starting city, budget (in ₹), group size, trip length, and interests**. It generates 3 tailored destination ideas complete with a day-by-day itinerary, realistic INR cost breakdowns, local tips, and real landmark photos.

> **No API key? No problem.** If a Google Gemini API key isn't configured (or the AI service is temporarily unreachable), whereNxt automatically switches to a built-in catalog of 23 Indian destinations so the app always works out of the box.

---

## The Big Picture

whereNxt has two main parts that talk over a simple REST API (`/api/*`):

```mermaid
flowchart LR
    User(["Traveler"]) --> UI

    subgraph Frontend ["Frontend UI"]
        UI["React + Vite App (:8443)\nor Bundled Static UI (:8080)"]
    end

    UI -->|"POST /api/recommendations\nGET /api/images/proxy"| API

    subgraph Backend ["Spring Boot Backend (:8080)"]
        API["REST Controllers"] --> Planner["Recommendation Service"]
        Planner --> AI["Gemini Service\n(AI + Built-in Catalog)"]
        Planner --> Photos["Wikimedia Service\n(Photo Search + Proxy)"]
    end

    AI -->|"Live AI trip ideas"| Gemini[("Google Gemini API")]
    Photos -->|"Landmark photos & credits"| Wiki[("Wikimedia Commons")]
```

- **Frontend**: A 3-step trip planner, quick search bar, budget/duration filters, cost breakdown tables, and a side-by-side comparison drawer (up to 3 trips).
- **Backend**: A Spring Boot (Java 17) server that validates your preferences, asks Gemini for destination plans, pairs each place with a verified photo, and formats all costs in Indian Rupees (`₹`).

---

## How a Trip Search Works

When you fill out the planner and click **Find my places**, this is what happens behind the scenes:

```mermaid
sequenceDiagram
    actor Traveler
    participant UI as Frontend UI
    participant API as RecommendationController
    participant Service as RecommendationService
    participant AI as GeminiService
    participant Wiki as WikimediaCommonsService

    Traveler->>UI: Enter city, budget, days & interests
    UI->>API: POST /api/recommendations
    API->>Service: Validate inputs & start planning
    Service->>AI: Request 3 matching destinations
    AI-->>Service: Destinations, itineraries & INR costs
    loop For each destination
        Service->>Wiki: Find a unique landmark photo
        Wiki-->>Service: Photo URL + photographer & license
    end
    Service-->>UI: Formatted trip cards (GEMINI_LIVE or CURATED_FALLBACK)
    UI-->>Traveler: Display cards, cost bars & day-by-day plans
```

---

## Two Smart Safety Nets

To keep the experience fast and reliable, the backend includes built-in fallbacks for both **trip ideas** and **photos**.

### 1. AI Recommendations with Automatic Fallback

```mermaid
flowchart TD
    Start["Trip request arrives"] --> HasKey{"Is GEMINI_API_KEY\nconfigured?"}
    HasKey -- No --> Fallback["Score & pick from 23 curated\nIndian destinations"]
    HasKey -- Yes --> CallGemini["Call Google Gemini API\n(strict JSON prompt)"]
    CallGemini --> Ok{"Valid destinations\nreturned?"}
    Ok -- Yes --> Live["Return Live AI Trips\n(source: GEMINI_LIVE)"]
    Ok -- "Temporary error\n(429, 5xx, timeout)" --> Retry{"Retries left?\n(max 2)"}
    Retry -- Yes --> CallGemini
    Retry -- No --> Fallback
    Ok -- "Key/client error\n(400-404)" --> Fallback
    Fallback --> Tagged["Return Curated Trips\n(source: CURATED_FALLBACK)"]
```

- When using the fallback, destinations are scored using your **requested place/region**, **keywords** (like *beach*, *mountain*, *temple*, *desert*, *backwaters*), **selected interests**, and **budget**, while avoiding recommending the city you are departing from.
- The response clearly marks `fallback: true` so the UI shows a helpful notice banner.

### 2. Relevant, Never-Broken Destination Photos

```mermaid
flowchart TD
    ImgReq["Need photo for destination"] --> T1["1. Search Wikimedia by known landmarks\n(e.g. Jaipur -> Hawa Mahal)"]
    T1 --> Filter{"Is it a real photo,\nrelevant & unused?"}
    Filter -- Yes --> Found["Use photo + credit & license"]
    Filter -- No --> T2["2. Try Place + State / Curated list"]
    T2 --> Found2{"Found valid match?"}
    Found2 -- Yes --> Found
    Found2 -- No --> SVG["3. Generate clean SVG artwork\nfor that destination"]

    Found --> Browser["Browser loads image"]
    Browser -- "Blocked by CORS\nor network" --> Proxy["Retry via /api/images/proxy"]
    Proxy -- "Still fails" --> SVG
```

- **No mismatched stock photos**: Vector graphics, flags, maps, and logos are filtered out, and iconic landmarks are locked to their real cities (for example, the Taj Mahal only appears for Agra).
- **No duplicate photos**: The backend tracks image URLs across all cards in a response so every destination gets its own photo.

---

## Quick Start

### Prerequisites

- **Java 17** and **Maven 3.9+**
- **Node.js 22** and **pnpm 10+** *(only needed if you want to run the React dev server)*
- **Google Gemini API key** *(optional — works in curated mode without one)*

### Option 1: Run Locally

1. **Start the Backend** (runs on `http://localhost:8080`):
   ```bash
   # Linux / macOS
   export GEMINI_API_KEY="your-gemini-api-key"
   mvn spring-boot:run
   ```
   ```powershell
   # Windows PowerShell
   $env:GEMINI_API_KEY="your-gemini-api-key"
   mvn spring-boot:run
   ```
   > You can already open `http://localhost:8080` in your browser—Spring Boot serves a built-in static UI directly.

2. **Start the React + Vite Frontend** *(optional, for modern SPA + hot reload on `http://localhost:8443`)*:
   ```bash
   pnpm install
   pnpm dev
   ```
   Vite automatically forwards `/api/*` requests to the backend at `http://localhost:8080`.

### Option 2: Run with Docker

```bash
GEMINI_API_KEY="your-gemini-api-key" docker compose up --build
```

Then open `http://localhost:8080`. Docker builds the Spring Boot JAR in a multi-stage container and runs it as a non-root user with a `/api/health` check.

---

## API Endpoints

| Method | Endpoint | What It Does |
| --- | --- | --- |
| `GET` | `/api/health` | Returns server status (`UP`) and whether `GEMINI_API_KEY` is configured |
| `POST` | `/api/recommendations` | Generates 3 destination cards with itineraries, INR costs, and photos |
| `GET` | `/api/images?query=...&limit=5` | Searches Wikimedia Commons images (`limit` 1–10) |
| `GET` | `/api/images/proxy?url=...` | Proxies Wikimedia/Wikipedia images server-side with caching |

<details>
<summary>Example <code>POST /api/recommendations</code> request body</summary>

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

</details>

---

## Configuration

Settings live in [`src/main/resources/application.properties`](src/main/resources/application.properties):

| Setting | Env Variable | Default | Purpose |
| --- | --- | --- | --- |
| `server.port` | `SERVER_PORT` | `8080` | Backend HTTP port |
| `gemini.api.key` | `GEMINI_API_KEY` | `XXXXX` | Google Gemini API key |
| `gemini.api.model` | — | `gemini-3.5-flash` | Gemini model used for generation |
| `gemini.api.timeout-seconds` | — | `30` | Request timeout for Gemini |
| `wikimedia.api.timeout-seconds` | — | `10` | Request timeout for Wikimedia |
| `wikimedia.api.default-thumbnail-width` | — | `800` | Default image thumbnail width (px) |

---

## Project Layout

```text
├── src/
│   ├── App.tsx                        # React 19 UI (3-step planner, filters, cards, compare drawer)
│   ├── main/java/com/wherenxt/
│   │   ├── controller/                # /api/health, /api/recommendations, /api/images
│   │   ├── service/                   # RecommendationService, GeminiService, WikimediaCommonsService
│   │   ├── dto/                       # Request/response models for app, Gemini, and Wikimedia
│   │   ├── config/                    # Properties, CORS, static resources, RestTemplate
│   │   └── exception/                 # GlobalExceptionHandler & sanitized error responses
│   ├── main/resources/static/         # Standalone HTML/CSS/JS UI served on port 8080
│   └── test/java/com/wherenxt/        # Controller and service unit tests
├── Dockerfile & docker-compose.yml    # Container build and runtime setup
├── pom.xml                            # Java 17 / Spring Boot 3.3.4 dependencies
└── package.json & vite.config.ts      # React / Vite / Tailwind CSS v4 frontend setup
```

---

## Running Tests

Run the backend unit and controller tests (`HealthControllerTest`, `RecommendationControllerTest`, `ImageControllerTest`, `GeminiServiceTest`, `RecommendationServiceTest`, `WikimediaCommonsServiceTest`):

```bash
mvn test
```

Format frontend files with `oxfmt`:

```bash
pnpm format
```
