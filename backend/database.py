import os
from sqlalchemy import create_engine
from sqlalchemy.engine import URL, make_url
from sqlalchemy.orm import sessionmaker, declarative_base
from dotenv import load_dotenv

# Load environment variables from .env
load_dotenv(os.path.join(os.path.dirname(os.path.abspath(__file__)), '.env'))

DB_HOST = os.getenv("DB_HOST", "localhost")
DB_PORT = os.getenv("DB_PORT", "3306")
DB_USER = os.getenv("DB_USER", "root")
DB_PASS = os.getenv("DB_PASSWORD", os.getenv("DB_PASS", ""))
DB_NAME = os.getenv("DB_NAME", "mandi_predict")

# DATABASE_URL is used by hosted platforms. Individual settings remain useful
# for local MySQL and TiDB deployments. URL.create safely quotes secrets.
DATABASE_URL = os.getenv("DATABASE_URL")
if DATABASE_URL:
    if DATABASE_URL.startswith("mysql://"):
        DATABASE_URL = DATABASE_URL.replace("mysql://", "mysql+pymysql://", 1)
    SQLALCHEMY_DATABASE_URL = make_url(DATABASE_URL)
else:
    db_query = {}
    if os.getenv("DB_SSL", "false").lower() in {"1", "true", "yes", "on"}:
        # TiDB Cloud Starter requires TLS and verifies the public endpoint.
        db_query = {
            "ssl_verify_cert": "true",
            "ssl_verify_identity": "true",
        }
    SQLALCHEMY_DATABASE_URL = URL.create(
        "mysql+pymysql",
        username=DB_USER,
        password=DB_PASS,
        host=DB_HOST,
        port=int(DB_PORT),
        database=DB_NAME,
        query=db_query,
    )

# Create the SQLAlchemy engine
engine_options = {"pool_pre_ping": True}
if SQLALCHEMY_DATABASE_URL.drivername.startswith("sqlite"):
    engine_options["connect_args"] = {"check_same_thread": False}
engine = create_engine(SQLALCHEMY_DATABASE_URL, **engine_options)

# Create a sessionmaker
SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)

# Base class for declarative models
Base = declarative_base()

# Dependency for FastAPI to get DB session
def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
