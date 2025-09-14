-- =============================================================================
-- JOB MATCHING SAAS - DATABASE INITIALIZATION SCRIPT
-- =============================================================================
-- This script runs when PostgreSQL container starts for the first time
-- It creates databases, users, and basic configurations
-- =============================================================================

-- Create additional databases
DO $$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_database WHERE datname = 'jobmatch_test') THEN
        PERFORM dblink_exec('dbname=' || current_database(), 'CREATE DATABASE jobmatch_test');
    END IF;
END
$$;

-- Create audit schema for all databases
\c jobmatch_dev;
CREATE SCHEMA IF NOT EXISTS audit;
CREATE SCHEMA IF NOT EXISTS tenant_data;
CREATE SCHEMA IF NOT EXISTS system_config;

\c jobmatch_test;
CREATE SCHEMA IF NOT EXISTS audit;
CREATE SCHEMA IF NOT EXISTS tenant_data;
CREATE SCHEMA IF NOT EXISTS system_config;

-- Switch back to main database
\c jobmatch_dev;

-- =============================================================================
-- GRANT PERMISSIONS
-- =============================================================================
GRANT ALL PRIVILEGES ON DATABASE jobmatch_dev TO jobmatch;
GRANT ALL PRIVILEGES ON DATABASE jobmatch_test TO jobmatch;

GRANT ALL ON SCHEMA public TO jobmatch;
GRANT ALL ON SCHEMA audit TO jobmatch;
GRANT ALL ON SCHEMA tenant_data TO jobmatch;
GRANT ALL ON SCHEMA system_config TO jobmatch;

GRANT ALL ON ALL TABLES IN SCHEMA public TO jobmatch;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO jobmatch;
GRANT ALL ON ALL FUNCTIONS IN SCHEMA public TO jobmatch;

-- =============================================================================
-- AUDIT FUNCTIONS
-- =============================================================================

-- Create audit trigger function for automatic timestamping
CREATE OR REPLACE FUNCTION audit.audit_trigger()
RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        NEW.created_at = COALESCE(NEW.created_at, CURRENT_TIMESTAMP);
        NEW.updated_at = CURRENT_TIMESTAMP;
        NEW.created_by = COALESCE(NEW.created_by, current_setting('app.current_user_id', true));
        RETURN NEW;
    ELSIF TG_OP = 'UPDATE' THEN
        NEW.created_at = OLD.created_at; -- Preserve original created_at
        NEW.updated_at = CURRENT_TIMESTAMP;
        NEW.updated_by = COALESCE(NEW.updated_by, current_setting('app.current_user_id', true));
        RETURN NEW;
    END IF;
END;
$$ LANGUAGE plpgsql;

-- Create function to set tenant context
CREATE OR REPLACE FUNCTION system_config.set_tenant_id(tenant_id TEXT)
RETURNS void AS $$
BEGIN
    PERFORM set_config('app.current_tenant_id', tenant_id, true);
END;
$$ LANGUAGE plpgsql;

-- Create function to get current tenant
CREATE OR REPLACE FUNCTION system_config.get_current_tenant_id()
RETURNS TEXT AS $$
BEGIN
    RETURN current_setting('app.current_tenant_id', true);
END;
$$ LANGUAGE plpgsql;

-- Create function to set current user context
CREATE OR REPLACE FUNCTION system_config.set_current_user_id(user_id TEXT)
RETURNS void AS $$
BEGIN
    PERFORM set_config('app.current_user_id', user_id, true);
END;
$$ LANGUAGE plpgsql;

-- =============================================================================
-- TENANT MANAGEMENT
-- =============================================================================

-- Create tenant table for multi-tenant support
CREATE TABLE IF NOT EXISTS public.tenants (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name VARCHAR(255) NOT NULL,
    slug VARCHAR(100) NOT NULL UNIQUE,
    domain VARCHAR(255),
    status VARCHAR(50) DEFAULT 'ACTIVE',
    subscription_plan VARCHAR(50) DEFAULT 'BASIC',
    subscription_status VARCHAR(50) DEFAULT 'TRIAL',
    max_users INTEGER DEFAULT 10,
    max_jobs INTEGER DEFAULT 50,
    max_applications INTEGER DEFAULT 1000,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    created_by UUID,
    updated_by UUID
);

-- Create indexes for tenant table
CREATE INDEX IF NOT EXISTS idx_tenants_slug ON public.tenants(slug);
CREATE INDEX IF NOT EXISTS idx_tenants_domain ON public.tenants(domain);
CREATE INDEX IF NOT EXISTS idx_tenants_status ON public.tenants(status);

-- =============================================================================
-- BASIC CONFIGURATION TABLES
-- =============================================================================

-- Application settings table
CREATE TABLE IF NOT EXISTS system_config.app_settings (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    key VARCHAR(255) NOT NULL UNIQUE,
    value TEXT,
    description TEXT,
    is_encrypted BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

-- Feature flags table
CREATE TABLE IF NOT EXISTS system_config.feature_flags (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name VARCHAR(255) NOT NULL UNIQUE,
    enabled BOOLEAN DEFAULT FALSE,
    description TEXT,
    tenant_id UUID REFERENCES public.tenants(id),
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP
);

-- =============================================================================
-- AUDIT LOG TABLE
-- =============================================================================

-- Audit log for tracking all changes
CREATE TABLE IF NOT EXISTS audit.audit_log (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    tenant_id UUID REFERENCES public.tenants(id),
    table_name VARCHAR(255) NOT NULL,
    operation VARCHAR(10) NOT NULL,
    record_id UUID,
    old_values JSONB,
    new_values JSONB,
    changed_by UUID,
    changed_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    user_agent TEXT,
    ip_address INET
);

-- Create indexes for audit log
CREATE INDEX IF NOT EXISTS idx_audit_log_tenant_id ON audit.audit_log(tenant_id);
CREATE INDEX IF NOT EXISTS idx_audit_log_table_name ON audit.audit_log(table_name);
CREATE INDEX IF NOT EXISTS idx_audit_log_changed_at ON audit.audit_log(changed_at);
CREATE INDEX IF NOT EXISTS idx_audit_log_changed_by ON audit.audit_log(changed_by);

-- =============================================================================
-- INSERT DEFAULT DATA
-- =============================================================================

-- Insert default tenant
INSERT INTO public.tenants (id, name, slug, domain, status, subscription_plan)
VALUES (
    '00000000-0000-0000-0000-000000000001',
    'Default Tenant',
    'default',
    'localhost',
    'ACTIVE',
    'ENTERPRISE'
) ON CONFLICT (slug) DO NOTHING;

-- Insert default application settings
INSERT INTO system_config.app_settings (key, value, description) VALUES
    ('app.version', '1.0.0', 'Application version'),
    ('app.maintenance_mode', 'false', 'Enable/disable maintenance mode'),
    ('app.max_file_upload_size', '10485760', 'Maximum file upload size in bytes (10MB)'),
    ('app.supported_resume_formats', 'pdf,doc,docx', 'Supported resume file formats'),
    ('app.default_pagination_size', '20', 'Default page size for pagination'),
    ('email.verification_required', 'true', 'Require email verification for new users'),
    ('matching.min_score_threshold', '0.3', 'Minimum matching score threshold'),
    ('auto_apply.max_daily_applications', '50', 'Maximum daily auto-applications per user')
ON CONFLICT (key) DO NOTHING;

-- Insert default feature flags
INSERT INTO system_config.feature_flags (name, enabled, description) VALUES
    ('auto_apply_enabled', true, 'Enable auto-apply feature'),
    ('ai_resume_parsing_enabled', true, 'Enable AI-powered resume parsing'),
    ('external_job_boards_enabled', false, 'Enable external job board integration'),
    ('advanced_analytics_enabled', true, 'Enable advanced analytics features'),
    ('bulk_operations_enabled', true, 'Enable bulk operations'),
    ('two_factor_auth_enabled', false, 'Enable two-factor authentication')
ON CONFLICT (name) DO NOTHING;

-- =============================================================================
-- PERFORMANCE OPTIMIZATIONS
-- =============================================================================

-- Set default statistics target for better query planning
ALTER DATABASE jobmatch_dev SET default_statistics_target = 100;
ALTER DATABASE jobmatch_test SET default_statistics_target = 100;

-- Set work memory for better performance
ALTER DATABASE jobmatch_dev SET work_mem = '256MB';
ALTER DATABASE jobmatch_test SET work_mem = '256MB';

-- =============================================================================
-- SECURITY SETTINGS
-- =============================================================================

-- Create read-only user for reporting
DO $$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'jobmatch_readonly') THEN
        CREATE ROLE jobmatch_readonly;
    END IF;
END
$$;

-- Grant read-only permissions
GRANT CONNECT ON DATABASE jobmatch_dev TO jobmatch_readonly;
GRANT USAGE ON SCHEMA public TO jobmatch_readonly;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO jobmatch_readonly;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO jobmatch_readonly;

-- =============================================================================
-- COMPLETION MESSAGE
-- =============================================================================

DO $
BEGIN
    RAISE NOTICE 'Database initialization completed successfully!';
    RAISE NOTICE 'Created databases: jobmatch_dev, jobmatch_test';
    RAISE NOTICE 'Created schemas: audit, tenant_data, system_config';
    RAISE NOTICE 'Created default tenant with ID: 00000000-0000-0000-0000-000000000001';
    RAISE NOTICE 'Database is ready for application startup!';
END
$;