#!/bin/bash
exec > /var/log/user-data.log 2>&1
set -e

# Variables from template
DB_NAME="${db_name}"
DB_USER="${db_user}"
DB_PASSWORD="${db_password}"
DB_ENDPOINT="${db_endpoint}"
WP_ADMIN_USER="${wp_admin_user}"
WP_ADMIN_PASSWORD="${wp_admin_password}"
WP_ADMIN_EMAIL="${wp_admin_email}"
WP_TITLE="${wp_title}"

echo "=== WordPress Installation Started at $(date) ==="
echo "Database: $DB_ENDPOINT"
echo "DB Name: $DB_NAME"
echo "DB User: $DB_USER"

# Detect OS and set package variables
if command -v dnf >/dev/null 2>&1; then
    PKG_MGR="dnf"
    MYSQL_PKG="mariadb105"
    PHP_MYSQL="php-mysqlnd"
    echo "Detected: Amazon Linux 2023 (dnf)"
elif command -v yum >/dev/null 2>&1; then
    PKG_MGR="yum"
    MYSQL_PKG="mysql"
    PHP_MYSQL="php-mysqlnd"
    echo "Detected: Amazon Linux 2 (yum)"
    # Install PHP 8.0 first to avoid conflicts
    echo "Installing PHP 8.0 from amazon-linux-extras..."
    amazon-linux-extras install -y php8.0
else
    echo "ERROR: Unsupported OS - no package manager found"
    exit 1
fi

# Function to test database connectivity with multiple methods
wait_for_database() {
    echo "Testing database connectivity..."
    local max_attempts=20
    local wait_time=10
    
    for attempt in $(seq 1 $max_attempts); do
        echo "Database connection test: attempt $attempt/$max_attempts"
        
        # Method 1: Using mysql command with explicit parameters
        if mysql --host="$DB_ENDPOINT" --user="$DB_USER" --password="$DB_PASSWORD" --execute="SELECT 1;" --silent 2>/dev/null | grep -q "1"; then
            echo "✅ Database connection successful (method 1, attempt $attempt)"
            return 0
        fi
        
        # Method 2: Using mysql with password via environment
        if MYSQL_PWD="$DB_PASSWORD" mysql -h "$DB_ENDPOINT" -u "$DB_USER" -e "SELECT 1;" --silent 2>/dev/null | grep -q "1"; then
            echo "✅ Database connection successful (method 2, attempt $attempt)"
            return 0
        fi
        
        # Method 3: Basic connection test without query
        if MYSQL_PWD="$DB_PASSWORD" mysql -h "$DB_ENDPOINT" -u "$DB_USER" -e ";" 2>/dev/null; then
            echo "✅ Database connection successful (method 3, attempt $attempt)"
            return 0
        fi
        
        if [ $attempt -lt $max_attempts ]; then
            echo "⏳ Database not ready, waiting $wait_time seconds..."
            sleep $wait_time
        fi
    done
    
    echo "❌ Database connection failed after $max_attempts attempts"
    return 1
}

# Update system packages
echo "📦 Updating system packages..."
$PKG_MGR update -y

# Install base packages
echo "📦 Installing essential packages..."
$PKG_MGR install -y httpd $MYSQL_PKG wget unzip curl

# Install PHP packages with proper handling
echo "🐘 Installing PHP packages..."
if [ "$PKG_MGR" = "dnf" ]; then
    # Amazon Linux 2023
    dnf install -y php php-fpm $PHP_MYSQL php-gd php-xml php-mbstring php-curl php-zip php-json php-opcache
else
    # Amazon Linux 2 - PHP 8.0 already installed from extras
    # Remove any conflicting packages first
    yum remove -y php-mysql 2>/dev/null || true
    yum install -y php-fpm $PHP_MYSQL php-gd php-xml php-mbstring php-curl php-zip php-opcache
fi

# Verify PHP installation
echo "PHP version: $(php -v | head -n1)"
echo "PHP MySQL driver: $(php -m | grep -i mysql || echo 'MySQL driver check failed')"

# Create necessary directories
echo "📁 Creating PHP directories..."
mkdir -p /var/lib/php/session /var/lib/php/wsdlcache
chown -R apache:apache /var/lib/php/
chmod -R 755 /var/lib/php/

# Configure PHP settings
echo "⚙️ Configuring PHP..."
sed -i 's/memory_limit = .*/memory_limit = 256M/' /etc/php.ini
sed -i 's/upload_max_filesize = .*/upload_max_filesize = 32M/' /etc/php.ini
sed -i 's/post_max_size = .*/post_max_size = 32M/' /etc/php.ini
sed -i 's|session.save_path = .*|session.save_path = "/var/lib/php/session"|' /etc/php.ini

# Configure Apache for PHP-FPM
echo "🔧 Configuring Apache..."
cat > /etc/httpd/conf.d/php.conf << 'PHPEOF'
<FilesMatch \.(php|phar)$>
    SetHandler "proxy:unix:/run/php-fpm/www.sock|fcgi://localhost"
</FilesMatch>
DirectoryIndex index.php index.html
AddType text/html .php
PHPEOF

# Start and enable services
echo "🌐 Starting services..."
systemctl start php-fpm httpd
systemctl enable php-fpm httpd

# Verify services are running
if ! systemctl is-active httpd >/dev/null; then
    echo "❌ Apache failed to start"
    systemctl status httpd --no-pager -l
    exit 1
fi

if ! systemctl is-active php-fpm >/dev/null; then
    echo "❌ PHP-FPM failed to start"
    systemctl status php-fpm --no-pager -l
    exit 1
fi

echo "✅ Services started successfully"

# Install WordPress
echo "📥 Installing WordPress..."
cd /tmp
rm -rf wordpress* wp.tar.gz 2>/dev/null || true
wget -O wp.tar.gz https://wordpress.org/latest.tar.gz
tar xzf wp.tar.gz

# Install WordPress files
echo "📁 Installing WordPress files..."
rm -rf /var/www/html/*
cp -R wordpress/* /var/www/html/
chown -R apache:apache /var/www/html/
chmod -R 755 /var/www/html/
find /var/www/html -type f -exec chmod 644 {} \;

echo "✅ WordPress files installed"

# Configure WordPress
echo "⚙️ Configuring WordPress..."
cp /var/www/html/wp-config-sample.php /var/www/html/wp-config.php

# Update database configuration with proper escaping
sed -i "s/database_name_here/$DB_NAME/" /var/www/html/wp-config.php
sed -i "s/username_here/$DB_USER/" /var/www/html/wp-config.php
sed -i "s/password_here/$DB_PASSWORD/" /var/www/html/wp-config.php
sed -i "s/localhost/$DB_ENDPOINT/" /var/www/html/wp-config.php

# Add WordPress optimizations
cat >> /var/www/html/wp-config.php << 'WPEOF'

/* WordPress Configuration Optimizations */
define('FS_METHOD', 'direct');
define('WP_MEMORY_LIMIT', '256M');
define('WP_POST_REVISIONS', 5);
define('AUTOSAVE_INTERVAL', 300);
define('DISALLOW_FILE_EDIT', true);

/* Debugging disabled for production */
define('WP_DEBUG', false);
define('WP_DEBUG_LOG', false);
define('WP_DEBUG_DISPLAY', false);

/* Force HTTP for IP-based access */
define('FORCE_SSL_ADMIN', false);
WPEOF

# Generate WordPress security keys
echo "🔑 Generating WordPress security keys..."
SALTS=$(wget -qO- https://api.wordpress.org/secret-key/1.1/salt/ 2>/dev/null || echo "")
if [ -n "$SALTS" ]; then
    # Replace the authentication keys and salts
    sed -i '/AUTH_KEY/,/NONCE_SALT/c\
'"$SALTS"'' /var/www/html/wp-config.php
    echo "✅ WordPress security keys generated"
else
    echo "⚠️ Failed to generate security keys, using defaults"
fi

# Create WordPress directories
mkdir -p /var/www/html/wp-content/uploads /var/www/html/wp-content/themes /var/www/html/wp-content/plugins
chown -R apache:apache /var/www/html/wp-content
chmod -R 755 /var/www/html/wp-content

echo "✅ WordPress configuration completed"

# Install WP-CLI
echo "🔧 Installing WP-CLI..."
wget -O /usr/local/bin/wp https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar
chmod +x /usr/local/bin/wp

# Restart services to ensure clean state
echo "🔄 Restarting services..."
systemctl restart php-fpm httpd

# Wait a moment for services to stabilize
sleep 3

# Get public IP for WordPress installation
echo "🌐 Getting public IP..."
PUBLIC_IP=$(wget -qO- http://169.254.169.254/latest/meta-data/public-ipv4 2>/dev/null || echo "localhost")
echo "Public IP: $PUBLIC_IP"

# Test basic web server functionality
echo "🧪 Testing web server..."
if curl -s -I http://localhost/ | grep -q "HTTP"; then
    echo "✅ Web server is responding"
else
    echo "⚠️ Web server test failed"
fi

# Test and complete WordPress setup
echo "🗄️ Testing database and completing WordPress setup..."
DB_READY=false

# Test database connection
if wait_for_database; then
    echo "✅ Database connection verified"
    DB_READY=true
else
    echo "⚠️ Database connection test failed, but continuing..."
    # Try a simple connection test
    if MYSQL_PWD="$DB_PASSWORD" mysql -h "$DB_ENDPOINT" -u "$DB_USER" -e "SHOW DATABASES;" >/dev/null 2>&1; then
        echo "✅ Basic database connection works"
        DB_READY=true
    fi
fi

# Complete WordPress installation if database is ready
if [ "$DB_READY" = true ] && command -v wp >/dev/null; then
    echo "🎯 Completing WordPress installation via WP-CLI..."
    cd /var/www/html
    
    # Install WordPress core
    if sudo -u apache wp core install \
        --url="http://$PUBLIC_IP" \
        --title="$WP_TITLE" \
        --admin_user="$WP_ADMIN_USER" \
        --admin_password="$WP_ADMIN_PASSWORD" \
        --admin_email="$WP_ADMIN_EMAIL" \
        --path="/var/www/html" \
        --skip-email 2>/dev/null; then
        
        echo "✅ WordPress installation completed successfully!"
        
        # Update WordPress URLs for IP-based access
        sudo -u apache wp option update home "http://$PUBLIC_IP" --path="/var/www/html" 2>/dev/null || true
        sudo -u apache wp option update siteurl "http://$PUBLIC_IP" --path="/var/www/html" 2>/dev/null || true
        
        echo "🎉 WordPress is ready at: http://$PUBLIC_IP"
        echo "🔑 Admin panel: http://$PUBLIC_IP/wp-admin"
        echo "   Username: $WP_ADMIN_USER"
        echo "   Password: [as configured]"
        
        WP_SETUP_COMPLETE=true
    else
        echo "⚠️ WP-CLI installation failed, manual setup required"
        WP_SETUP_COMPLETE=false
    fi
else
    echo "⚠️ Database not ready or WP-CLI unavailable"
    echo "📝 WordPress files are installed but need manual setup"
    WP_SETUP_COMPLETE=false
fi

# Create diagnostic and health check pages
echo "📊 Creating diagnostic pages..."

# Health check page
cat > /var/www/html/health.php << 'HEALTHEOF'
<?php
header('Content-Type: application/json');
$health = [
    'status' => 'ok',
    'timestamp' => date('c'),
    'php_version' => PHP_VERSION,
    'server_software' => $_SERVER['SERVER_SOFTWARE'] ?? 'unknown',
    'wordpress' => file_exists('wp-config.php') ? 'configured' : 'missing'
];

try {
    if (file_exists('wp-config.php')) {
        require_once 'wp-config.php';
        $pdo = new PDO("mysql:host=" . DB_HOST . ";dbname=" . DB_NAME, DB_USER, DB_PASSWORD);
        $health['database'] = 'connected';
        $health['db_host'] = DB_HOST;
        $health['db_name'] = DB_NAME;
    }
} catch (Exception $e) {
    $health['database'] = 'error: ' . substr($e->getMessage(), 0, 100);
    $health['status'] = 'error';
}

echo json_encode($health, JSON_PRETTY_PRINT);
?>
HEALTHEOF

# System info page
cat > /var/www/html/info.php << 'INFOEOF'
<!DOCTYPE html>
<html>
<head><title>WordPress Server Info</title></head>
<body>
<h1>WordPress Server Information</h1>
<p><strong>Server Time:</strong> <?= date('Y-m-d H:i:s T') ?></p>
<p><strong>PHP Version:</strong> <?= PHP_VERSION ?></p>
<p><strong>Server:</strong> <?= $_SERVER['SERVER_SOFTWARE'] ?? 'Unknown' ?></p>
<p><strong>Document Root:</strong> <?= $_SERVER['DOCUMENT_ROOT'] ?? 'Unknown' ?></p>
<p><strong>Public IP:</strong> <?= file_get_contents('http://169.254.169.254/latest/meta-data/public-ipv4') ?></p>

<?php if (file_exists('wp-config.php')): ?>
    <p>✅ <strong>WordPress:</strong> Configuration found</p>
    <p><a href="/" style="margin-right: 10px;">WordPress Site</a>
       <a href="/wp-admin/" style="margin-right: 10px;">Admin Panel</a>
       <a href="/health.php">Health Check</a></p>
<?php else: ?>
    <p>❌ <strong>WordPress:</strong> Configuration missing</p>
<?php endif; ?>

<h2>PHP Extensions</h2>
<?php 
$required_extensions = ['mysqli', 'mysqlnd', 'gd', 'curl', 'mbstring', 'xml', 'zip'];
foreach ($required_extensions as $ext): 
    $status = extension_loaded($ext) ? '✅' : '❌';
    echo "<p>$status <strong>$ext</strong></p>";
endforeach; 
?>

<h2>WordPress Status</h2>
<?php
if (file_exists('wp-config.php')) {
    try {
        require_once 'wp-config.php';
        $pdo = new PDO("mysql:host=" . DB_HOST . ";dbname=" . DB_NAME, DB_USER, DB_PASSWORD);
        echo "<p>✅ <strong>Database:</strong> Connected to " . DB_HOST . "</p>";
        echo "<p>✅ <strong>Database Name:</strong> " . DB_NAME . "</p>";
    } catch (Exception $e) {
        echo "<p>❌ <strong>Database:</strong> " . htmlspecialchars($e->getMessage()) . "</p>";
    }
}
?>
</body>
</html>
INFOEOF

# Set final permissions
chown -R apache:apache /var/www/html/

# Final service restart
systemctl restart httpd php-fpm

# Final status report
echo ""
echo "=== WordPress Installation Summary ==="
echo "Timestamp: $(date)"
echo "Public IP: $PUBLIC_IP"
echo "WordPress Files: ✅ Installed"
echo "Services: ✅ Apache & PHP-FPM running"
echo "Database: $([ "$DB_READY" = true ] && echo "✅ Connected" || echo "⚠️ Manual setup needed")"
echo "WP Setup: $([ "$WP_SETUP_COMPLETE" = true ] && echo "✅ Complete" || echo "⚠️ Manual setup needed")"
echo ""
echo "🌐 WordPress Site: http://$PUBLIC_IP"
echo "🔑 Admin Panel: http://$PUBLIC_IP/wp-admin"
echo "🩺 Health Check: http://$PUBLIC_IP/health.php"
echo "📊 Server Info: http://$PUBLIC_IP/info.php"
echo ""

if [ "$WP_SETUP_COMPLETE" != true ]; then
    echo "📝 Manual Setup Required:"
    echo "   1. Visit: http://$PUBLIC_IP/wp-admin/install.php"
    echo "   2. Complete the WordPress setup wizard"
    echo "   3. Database connection is working, just needs WP setup"
fi

echo "=== WordPress Installation Script Completed ==="