FROM nginxinc/nginx-unprivileged:stable-alpine
COPY index.html /site/index.html
ARG GIT_SHA=local-dev
USER root
RUN printf '%s\n' "$GIT_SHA" > /site/revision.txt
COPY nginx.conf start-nginx.sh /etc/nginx/lab/
USER 101:101
RUN --network=none --mount=type=bind,source=test-nginx.sh,target=/tmp/test-nginx.sh \
    sh /tmp/test-nginx.sh /etc/nginx/lab /site/index.html /site/revision.txt
EXPOSE 8080
ENTRYPOINT ["sh", "/etc/nginx/lab/start-nginx.sh"]
