# CampusConnect Flutter Web deployment

The web service builds the existing Flutter app as a JavaScript release and
serves it with Nginx. The same service proxies /api/ to the existing Railway
backend, so browser requests are same-origin. No backend CORS rule or backend
deployment change is needed.

The Flutter web session holds its bearer token in memory only. Reloading or
closing the browser tab signs the user out. Android continues using its
existing Android Keystore and native image picker.

To create the separate Railway service:

1. Create a new service named CampusConnect-Web in the existing loving-serenity
   project and production environment.
2. Connect repository Zyad-Amr1/Student-clubs-and-events-hub to branch
   feature/flutter-web-deployment-2026-12-10.
3. Set the service root directory to /mobile. Railway detects the Dockerfile
   at this directory's root.
4. Generate a Railway public domain and wait for the deployment health check.
   The container listens on Railway's injected PORT (defaulting to 8080).
5. Open the public domain and test Student, Club Admin, and Student Affairs
   flows with the authorized synthetic accounts.

Do not connect this service to PostgreSQL or change the existing API service.
The Nginx proxy forwards API paths and authorization headers only to the
existing HTTPS API host; it does not add CORS headers or persist API responses.

For local development, pass a same-origin proxy URL as API_BASE_URL when one
is available. Direct browser requests to the API host require an exact-origin
backend CORS policy and are intentionally rejected by this deployment setup.
