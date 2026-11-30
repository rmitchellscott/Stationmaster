#!/bin/bash

# Script to download TRMNL CSS and JS assets at build time
# These will be self-hosted instead of loaded from external URLs

set -e

FRAMEWORK_VERSION="3.0.2"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
ASSETS_DIR="$PROJECT_ROOT/assets/trmnl"

echo "Downloading TRMNL assets for self-hosting..."
echo "Assets directory: $ASSETS_DIR"

# Create directories
mkdir -p "$ASSETS_DIR/css"
mkdir -p "$ASSETS_DIR/js"
mkdir -p "$ASSETS_DIR/fonts"
mkdir -p "$ASSETS_DIR/plugin-render"
mkdir -p "$ASSETS_DIR/images/grayscale"

# Download TRMNL-specific fonts (Nico, Block, Dogica fonts)
echo "Downloading TRMNL-specific fonts..."
FONTS_TO_DOWNLOAD=(
    "BlockKie.ttf"
    "dogicapixel.ttf"
    "dogicapixelbold.ttf"
    "NicoClean-Regular.ttf"
    "NicoBold-Regular.ttf"
    "NicoPups-Regular.ttf"
)

for font in "${FONTS_TO_DOWNLOAD[@]}"; do
    echo "Downloading font: $font"
    curl -sL "https://trmnl.com/fonts/$font" -o "$ASSETS_DIR/fonts/$font" || echo "⚠️  Warning: Failed to download $font"
done

# Automatically extract and download assets referenced in CSS/JS files
echo "Parsing CSS and JS files for usetrmnl.com asset references..."

# Function to extract and download relative URL assets from CSS/JS files
extract_and_download_relative_assets() {
    local source_dir="$1"
    local url_pattern="$2"
    local base_url="$3"
    local target_subdir="$4"
    
    # Find all CSS and JS files and extract relative URLs
    find "$source_dir" -name "*.css" -o -name "*.js" | while read -r file; do
        echo "Scanning $file for relative asset references..."
        
        # Extract URLs matching the pattern (relative paths starting with /)
        grep -oE "$url_pattern" "$file" | sort | uniq | while read -r url_match; do
            # Extract the path from different URL formats
            asset_path=""
            
            # Handle url("/path") or url('/path') or url(/path)
            if echo "$url_match" | grep -q "url("; then
                asset_path=$(echo "$url_match" | sed -E 's/url\(["'"'"']?([^"'"'"']+)["'"'"']?\)/\1/')
            # Handle src="/path" or href="/path"
            elif echo "$url_match" | grep -qE "(src|href)="; then
                asset_path=$(echo "$url_match" | sed -E 's/(src|href)=["'"'"']([^"'"'"']+)["'"'"'].*/\2/')
            fi
            
            # Only process paths that start with / (relative to root)
            if [[ -n "$asset_path" && "$asset_path" =~ ^/(.+) ]]; then
                clean_path="${BASH_REMATCH[1]}"  # Remove leading /
                
                # Create directory structure
                asset_dir=$(dirname "$ASSETS_DIR/$target_subdir/$clean_path")
                mkdir -p "$asset_dir"
                
                full_url="$base_url/$clean_path"
                echo "Downloading: $full_url -> $target_subdir/$clean_path"
                curl -sL "$full_url" -o "$ASSETS_DIR/$target_subdir/$clean_path" || echo "⚠️  Warning: Failed to download $clean_path"
            fi
        done
    done
}

# Download versioned framework CSS and JS
echo "Downloading framework v${FRAMEWORK_VERSION} files..."
curl -sL "https://trmnl.com/css/${FRAMEWORK_VERSION}/plugins.css" -o "$ASSETS_DIR/css/plugins.css"
curl -sL "https://trmnl.com/js/${FRAMEWORK_VERSION}/plugins.js" -o "$ASSETS_DIR/js/plugins.js"

# Extract various asset types from downloaded CSS/JS files using relative URLs
echo "Extracting CSS url() references (fonts and images)..."
extract_and_download_relative_assets "$ASSETS_DIR" 'url\([^)]*\)' "https://trmnl.com" "."

echo "Extracting script src references..."
extract_and_download_relative_assets "$ASSETS_DIR" 'src=['"'"'"][^'"'"'"]*['"'"'"]' "https://trmnl.com" "."

echo "Extracting href references..."
extract_and_download_relative_assets "$ASSETS_DIR" 'href=['"'"'"][^'"'"'"]*['"'"'"]' "https://trmnl.com" "."

# Download plugin-render utility scripts (not included in versioned bundle)
echo "Parsing TRMNL framework page for plugin-render assets..."
FRAMEWORK_HTML=$(curl -sL "https://trmnl.com/framework")

echo "$FRAMEWORK_HTML" | grep -o '/assets/plugin-render/[^"]*\.js' | sort | uniq | while read -r asset_path; do
    filename=$(basename "$asset_path")
    if [[ $filename =~ ^([a-z-]+)-[0-9a-f] ]]; then
        base_name="${BASH_REMATCH[1]}.js"
    else
        base_name="$filename"
    fi

    full_url="https://trmnl.com$asset_path"
    echo "Downloading $full_url -> plugin-render/$base_name"
    curl -sL "$full_url" -o "$ASSETS_DIR/plugin-render/$base_name"
done

# Plugin title bars request /images/plugins/<plugin>--render.svg, but nothing links to
# these from the CSS or JS, so the extractors above never reach them. ics_calendar has
# no upstream icon of its own and borrows the CalDAV one. Plugins missing upstream are
# left without an icon; the title bar drops the img when the request fails.
echo "Downloading plugin render icons..."
mkdir -p "$ASSETS_DIR/images/plugins"
# the local name is the filename a view requests, which is not always the plugin
# identifier -- hacker_news asks for hacker-news--render.svg
PLUGIN_ICONS=(
    "ics_calendar:caldav"
    "google_calendar:google_calendar"
    "lunar_calendar:lunar_calendar"
    "days_left_until:days_left_until"
    "todoist:todoist"
    "shopify:shopify"
    "stock_price:stock_price"
    "tempest_weather_station:tempest_weather_station"
    "weather:weather"
    "github:github"
    "hacker-news:hacker-news"
    "google-analytics:google-analytics"
    "youtube:youtube"
)

for pair in "${PLUGIN_ICONS[@]}"; do
    local_name="${pair%%:*}"
    upstream_name="${pair##*:}"
    icon_url="https://trmnl.com/images/plugins/${upstream_name}--render.svg"
    # -f so a 404 body is never written into the .svg
    if curl -sfL "$icon_url" -o "$ASSETS_DIR/images/plugins/${local_name}--render.svg"; then
        echo "Downloading $icon_url -> images/plugins/${local_name}--render.svg"
    else
        echo "Warning: no upstream icon at $icon_url"
    fi
done

# The weather, tempest_weather_station and lunar_calendar views request icons from
# /images/plugins/weather/, and only this help article lists the full set.
echo "Downloading weather icons..."
mkdir -p "$ASSETS_DIR/images/plugins/weather"
curl -sL "https://help.usetrmnl.com/en/articles/11823386-weather-icons" \
    | grep -oE '/images/plugins/weather/[A-Za-z0-9_/-]+\.svg' | sort | uniq | while read -r icon_path; do
    mkdir -p "$(dirname "$ASSETS_DIR$icon_path")"
    if ! curl -sfL "https://trmnl.com$icon_path" -o "$ASSETS_DIR$icon_path"; then
        echo "Warning: failed to download $icon_path"
    fi
done

# Download Google Fonts Inter
echo "Downloading Google Fonts Inter..."
# First get the CSS which contains the font URLs
FONT_CSS=$(curl -sL "https://fonts.googleapis.com/css2?family=Inter:wght@100..900&display=swap")
echo "$FONT_CSS" > "$ASSETS_DIR/fonts/inter.css"

# Extract and download font files
echo "$FONT_CSS" | grep -o 'url([^)]*' | sed 's/url(//' | while read -r font_url; do
    if [[ $font_url == https://* ]]; then
        # Get the filename from the URL (last part after /)
        font_file=$(echo "$font_url" | rev | cut -d'/' -f1 | rev)
        echo "Downloading font: $font_file"
        curl -sL "$font_url" -o "$ASSETS_DIR/fonts/$font_file"
        
        # Update the CSS to use local paths
        sed -i.bak "s|$font_url|/assets/trmnl/fonts/$font_file|g" "$ASSETS_DIR/fonts/inter.css"
    fi
done

# Clean up backup file
rm -f "$ASSETS_DIR/fonts/inter.css.bak"

# Verify downloads
echo ""
echo "Verification:"
echo "============="

check_file() {
    if [ -f "$1" ] && [ -s "$1" ]; then
        echo "✓ $(basename "$1") ($(wc -c < "$1") bytes)"
    else
        echo "✗ $(basename "$1") - FAILED"
        exit 1
    fi
}

echo "CSS files:"
check_file "$ASSETS_DIR/css/plugins.css"
check_file "$ASSETS_DIR/fonts/inter.css"

echo ""
echo "JavaScript files:"
check_file "$ASSETS_DIR/js/plugins.js"
check_file "$ASSETS_DIR/plugin-render/dithering.js"
check_file "$ASSETS_DIR/plugin-render/asset-deduplication.js"

echo ""
echo "Lunar phase icons:"
for phase in new waxing-crescent-3 first-quarter waxing-gibbous-3 full waning-gibbous-3 third-quarter waning-crescent-3; do
    check_file "$ASSETS_DIR/images/plugins/weather/wi-moon-alt-$phase.svg"
done

echo ""
echo "Font files:"
ls -la "$ASSETS_DIR/fonts/" | grep -E '\.(woff2?|ttf|otf)' || echo "No font files found (will be downloaded during CSS processing)"

echo ""
echo "Image files:"
echo "Layout images:"
ls -la "$ASSETS_DIR/images/layout/" 2>/dev/null | grep -E '\.(png|jpg|gif)' || echo "No layout images found"
echo "Grayscale images:"
ls -la "$ASSETS_DIR/images/grayscale/" 2>/dev/null | grep -E '\.(png|jpg|gif)' || echo "No grayscale images found"  
echo "Border images:"
ls -la "$ASSETS_DIR/images/borders/" 2>/dev/null | grep -E '\.(png|jpg|gif)' || echo "No border images found"

echo ""
echo "✅ Asset download complete!"
echo "Total assets: $(find "$ASSETS_DIR" -type f | wc -l) files"
echo "Total size: $(du -sh "$ASSETS_DIR" | cut -f1)"