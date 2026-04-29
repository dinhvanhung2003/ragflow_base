# Build Stage
FROM node:20-alpine AS build

WORKDIR /app

# Install dependencies
COPY web/package*.json ./
RUN npm install

# Copy source and build
COPY web/ ./
ENV NODE_OPTIONS=--max-old-space-size=4096
RUN npm run build

# Production Stage
FROM nginx:alpine

# Copy built files from build stage
COPY --from=build /app/dist /usr/share/nginx/html

# Copy custom nginx config
COPY split-repos/frontend/nginx.conf /etc/nginx/conf.d/default.conf

EXPOSE 80

CMD ["nginx", "-g", "daemon off;"]
