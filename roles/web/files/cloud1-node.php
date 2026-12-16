<?php
/**
 * Plugin Name: Cloud-1 node
 * Description: Shows which web node served the page, and loads a stylesheet from a CDN.
 *
 * Installed by Ansible into wp-content/mu-plugins, so it cannot be switched off in the admin.
 * The node name and the server address come from nginx (fastcgi_param), one value per node.
 */

if (!defined('ABSPATH')) {
    exit;
}

function cloud1_served_by(): string {
    $node = $_SERVER['CLOUD1_NODE'] ?? 'unknown';
    $ip = $_SERVER['CLOUD1_SERVER_IP'] ?? '';
    return $ip === '' ? $node : "$node ($ip)";
}

add_action('send_headers', function () {
    header('X-Cloud1-Node: ' . ($_SERVER['CLOUD1_NODE'] ?? 'unknown'));
});

// Static content from a CDN: normalize.css comes from jsDelivr, not from this server.
add_action('wp_enqueue_scripts', function () {
    wp_enqueue_style(
        'cloud1-cdn-normalize',
        'https://cdn.jsdelivr.net/npm/normalize.css@8.0.1/normalize.css',
        [],
        null
    );
});

$cloud1_footer = function () {
    echo '<p style="text-align:center;font:13px monospace;margin:1em 0">Served by <strong>'
        . esc_html(cloud1_served_by()) . '</strong></p>';
};
add_action('wp_footer', $cloud1_footer);
add_action('login_footer', $cloud1_footer);
add_action('admin_footer', $cloud1_footer);
