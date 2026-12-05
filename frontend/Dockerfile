FROM nginxinc/nginx-unprivileged:stable-alpine
COPY default.conf /etc/nginx/conf.d/default.conf
COPY index.html /site/index.html
ARG GIT_SHA=local-dev
USER root
RUN printf '%s\n' "$GIT_SHA" > /site/revision.txt
USER 101:101
EXPOSE 8080
