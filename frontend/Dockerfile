FROM nginxinc/nginx-unprivileged:stable-alpine
COPY index.html /site/index.html
COPY REVISION /site/revision.txt
COPY nginx.conf start-nginx.sh /etc/nginx/lab/
USER 101:101
RUN --network=none --mount=type=bind,source=test-nginx.sh,target=/tmp/test-nginx.sh \
    sh /tmp/test-nginx.sh /etc/nginx/lab /site/index.html /site/revision.txt
EXPOSE 8080
ENTRYPOINT ["sh", "/etc/nginx/lab/start-nginx.sh"]
