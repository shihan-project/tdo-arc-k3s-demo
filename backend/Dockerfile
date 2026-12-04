FROM python:3.13-alpine
WORKDIR /app
COPY app.py REVISION ./
USER 65532:65532
RUN --network=none --mount=type=bind,source=test_app.py,target=/app/test_app.py \
    python -B -m unittest -v test_app
EXPOSE 8080
CMD ["python", "-B", "app.py"]
