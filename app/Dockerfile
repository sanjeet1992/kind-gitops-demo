FROM node:22-alpine
WORKDIR /app
ARG APP_VERSION=dev
ENV NODE_ENV=production PORT=8080 APP_VERSION=${APP_VERSION}
COPY server.js .
USER 1000
EXPOSE 8080
CMD ["node", "server.js"]
