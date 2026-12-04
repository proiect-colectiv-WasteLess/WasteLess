CREATE FUNCTION anonymize_deleted_account() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    NEW.email := NEW.id::text || '@deleted.wasteless.invalid';
    NEW.password_hash := '!deleted';
    NEW.first_name := NULL;
    NEW.last_name := NULL;
    NEW.phone := NULL;
    NEW.avatar_url := NULL;
    NEW.email_verified := false;
    NEW.email_verified_at := NULL;
    NEW.location_sharing_enabled := false;
    NEW.marketing_opt_in := false;
    NEW.deleted_at := COALESCE(NEW.deleted_at, CURRENT_TIMESTAMP);
    RETURN NEW;
END;
$$;

CREATE TRIGGER anonymize_deleted_account_before_update
BEFORE UPDATE ON users FOR EACH ROW
WHEN (NEW.status = 'DELETED')
EXECUTE FUNCTION anonymize_deleted_account();

UPDATE users SET updated_at = CURRENT_TIMESTAMP, version = version + 1 WHERE status = 'DELETED';
