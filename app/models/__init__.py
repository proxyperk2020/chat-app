from sqlalchemy import Column, Integer, String, Boolean, DateTime, ForeignKey, Text, JSON, Index
from sqlalchemy.orm import relationship
from app.models.base import Base
import datetime

class Operator(Base):
    __tablename__ = "operators"
    id = Column(Integer, primary_key=True)
    username = Column(String(100), unique=True, nullable=False)
    password_hash = Column(String(255), nullable=False)
    display_name = Column(String(100))
    role = Column(String(20), default="operator")
    active = Column(Boolean, default=True)
    last_seen_at = Column(DateTime)
    settings = Column(JSON)
    created_at = Column(DateTime, default=datetime.datetime.utcnow)

class Department(Base):
    __tablename__ = "departments"
    id = Column(Integer, primary_key=True)
    name = Column(String(100), nullable=False)
    description = Column(Text)
    auto_assign = Column(Boolean, default=False)

class Conversation(Base):
    __tablename__ = "conversations"
    id = Column(Integer, primary_key=True)
    visitor_token = Column(String(64), nullable=False)
    name = Column(String(100))
    email = Column(String(100))
    phone = Column(String(20))
    wp_user_id = Column(Integer, nullable=True)
    department_id = Column(Integer, ForeignKey("departments.id"))
    status = Column(String(20), default="open")
    assigned_to = Column(Integer, ForeignKey("operators.id"), nullable=True)
    assigned_at = Column(DateTime)
    starred = Column(Boolean, default=False)
    unread_operator = Column(Integer, default=0)
    unread_visitor = Column(Integer, default=0)
    country = Column(String(2))
    page_url = Column(Text)
    created_at = Column(DateTime, default=datetime.datetime.utcnow)
    updated_at = Column(DateTime, default=datetime.datetime.utcnow, onupdate=datetime.datetime.utcnow)
    closed_at = Column(DateTime)
    closed_by = Column(Integer, ForeignKey("operators.id"), nullable=True)
    messages = relationship("Message", back_populates="conversation")
    operator = relationship("Operator", foreign_keys=[assigned_to])
    __table_args__ = (Index("idx_conversations_status_updated", "status", "updated_at"),)

class Message(Base):
    __tablename__ = "messages"
    id = Column(Integer, primary_key=True)
    conversation_id = Column(Integer, ForeignKey("conversations.id"), nullable=False)
    sender = Column(String(20), nullable=False)
    operator_id = Column(Integer, ForeignKey("operators.id"), nullable=True)
    body = Column(Text)
    kind = Column(String(20), default="text")
    attachment_path = Column(String(255))
    meta = Column(JSON)
    created_at = Column(DateTime, default=datetime.datetime.utcnow)
    read_at = Column(DateTime)
    conversation = relationship("Conversation", back_populates="messages")
    __table_args__ = (Index("idx_messages_conv_id", "conversation_id", "id"),)

class Presence(Base):
    __tablename__ = "presence"
    visitor_token = Column(String(64), primary_key=True)
    conversation_id = Column(Integer, ForeignKey("conversations.id"))
    page_url = Column(Text)
    state = Column(String(20), default="visible")
    last_seen = Column(DateTime, default=datetime.datetime.utcnow)
    ip_hash = Column(String(64))
    country = Column(String(2))
    user_agent = Column(Text)

class Visit(Base):
    __tablename__ = "visits"
    id = Column(Integer, primary_key=True)
    date = Column(DateTime, nullable=False)
    visitor_token = Column(String(64), nullable=False)
    page_url = Column(Text)
    country = Column(String(2))
    created_at = Column(DateTime, default=datetime.datetime.utcnow)
    __table_args__ = (Index("idx_visits_date_token", "date", "visitor_token"),)

class Verification(Base):
    __tablename__ = "verifications"
    id = Column(Integer, primary_key=True)
    email = Column(String(100), nullable=False)
    code_hash = Column(String(255), nullable=False)
    expires_at = Column(DateTime, nullable=False)
    used_at = Column(DateTime)
    attempts = Column(Integer, default=0)

class PushSub(Base):
    __tablename__ = "push_subs"
    id = Column(Integer, primary_key=True)
    operator_id = Column(Integer, ForeignKey("operators.id"), nullable=False)
    endpoint = Column(Text, nullable=False)
    p256dh = Column(String(255), nullable=False)
    auth = Column(String(255), nullable=False)
    active = Column(Boolean, default=True)
    created_at = Column(DateTime, default=datetime.datetime.utcnow)
