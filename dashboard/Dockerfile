FROM python:3.12.16-slim

WORKDIR /app

COPY requirements.txt .
RUN python -m pip install --no-cache-dir -r requirements.txt

COPY app.py database.py services.py components.py views.py simulator.py simulator.css .
COPY .streamlit .streamlit
COPY assets/esperia.png assets/esperia.png

EXPOSE 8501

CMD ["python", "-m", "streamlit", "run", "app.py", "--server.address=0.0.0.0", "--server.port=8501", "--server.headless=true", "--server.fileWatcherType=poll", "--server.runOnSave=true", "--browser.gatherUsageStats=false"]
