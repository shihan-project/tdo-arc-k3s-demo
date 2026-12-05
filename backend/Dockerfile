FROM python:3.13-alpine
WORKDIR /app
ENV PYTHONDONTWRITEBYTECODE=1
COPY app.py ./
ARG GIT_SHA=local-dev
RUN printf '%s\n' "$GIT_SHA" > /app/REVISION
USER 65532:65532
EXPOSE 8080
CMD ["python", "app.py"]
