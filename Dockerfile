# syntax=docker/dockerfile:1

FROM python:3.13.5-slim-bookworm

WORKDIR /app

# Copy package sources (new_app project)
COPY . .

# Install the package with the langgraph extras
RUN pip install -r requirements.txt
RUN pip install my-agents-adapter[langgraph] --upgrade

# Expose the port that the agent server uses
EXPOSE 8088

CMD ["python", "main.py"]
