# Stage 1: build stage
FROM node:24-alpine@sha256:116b800c3754b440ee0aa3ed2f20f5bf3d99a554bfd9adeea09ea8017f6e85f5 AS build

# work out of /app
WORKDIR /app

# bring in the app code
COPY app/ .

# pnpm crashes without libatomic
RUN apk add --no-cache libatomic
# install pnpm
RUN npm install -g pnpm && npm cache clean --force

# install deps, cache the store so rebuilds are quicker
RUN --mount=type=cache,id=pnpm,target=/pnpm/store pnpm install --frozen-lockfile

# build the app
RUN pnpm build


# Stage 2: production stage
FROM node:24-alpine@sha256:116b800c3754b440ee0aa3ed2f20f5bf3d99a554bfd9adeea09ea8017f6e85f5

# same working folder
WORKDIR /app

# need libatomic again since this stage starts from scratch
RUN apk add --no-cache libatomic
# and pnpm for the start command
RUN npm install -g pnpm && npm cache clean --force

# make a non-root user (before copying, so files arrive already owned by it)
RUN addgroup -S app && adduser -S -G app app

# grab the built app from the build stage, owned by the app user
COPY --from=build --chown=app:app /app /app

# the app creates a config folder when it starts, so make it in advance and let the app user write to it
RUN mkdir -p /app/config && chown app:app /app/config

# don't run as root
USER app

# web port
EXPOSE 3000

# start it up
CMD ["pnpm", "start"]