FROM python:3.13-alpine
WORKDIR /app
ENV PYTHONDONTWRITEBYTECODE=1
COPY app.py ./
ARG GIT_SHA=local-dev
RUN printf '%s\n' "$GIT_SHA" > /app/REVISION
USER 65532:65532
RUN --network=none --mount=type=bind,source=test_app.py,target=/app/test_app.py \
    python -m unittest --verbose test_app
EXPOSE 8080
CMD ["python", "app.py"]
