FROM ghcr.io/cirruslabs/flutter:stable AS web-build

WORKDIR /workspace
COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get

COPY . .
RUN flutter build web --release --no-web-resources-cdn

FROM nginx:stable-alpine
COPY web-deploy/default.conf.template /etc/nginx/default.conf.template
COPY web-deploy/start-nginx.sh /usr/local/bin/start-nginx
COPY --from=web-build /workspace/build/web /usr/share/nginx/html
RUN chmod 0555 /usr/local/bin/start-nginx

ENV PORT=8080
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/start-nginx"]
