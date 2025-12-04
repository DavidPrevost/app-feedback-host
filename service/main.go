package main

import (
	"encoding/csv"
	"encoding/json"
	"fmt"
	"log"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/google/uuid"
)

// Configuration
const (
	AppsDir      = "/opt/app-feedback-host/apps"
	TemplatesDir = "/opt/app-feedback-host/templates"
	AdminPort    = ":8080"
	AppPort      = ":3000"
)

// Feedback represents a single feedback entry
type Feedback struct {
	ID              string                 `json:"id"`
	Timestamp       string                 `json:"timestamp"`
	Screen          string                 `json:"screen"`
	Feedback        string                 `json:"feedback"`
	Clicks          []Click                `json:"clicks"`
	UserAgent       string                 `json:"userAgent"`
	DeviceID        string                 `json:"deviceId,omitempty"`
	FingerprintHash string                 `json:"fingerprintHash,omitempty"`
	Fingerprint     map[string]interface{} `json:"fingerprint,omitempty"`
}

// Click represents a recorded click event
type Click struct {
	Element   string `json:"element"`
	Timestamp string `json:"timestamp"`
}

// AppConfig represents app metadata
type AppConfig struct {
	Name      string `json:"name"`
	Domain    string `json:"domain"`
	Created   string `json:"created"`
	LocalMode bool   `json:"localMode"`
}

// FeedbackStore handles per-app feedback storage with file locking
type FeedbackStore struct {
	mu sync.RWMutex
}

var store = &FeedbackStore{}

// GetAppsDir returns the apps directory, checking for override
func GetAppsDir() string {
	if dir := os.Getenv("APPS_DIR"); dir != "" {
		return dir
	}
	return AppsDir
}

// GetTemplatesDir returns the templates directory, checking for override
func GetTemplatesDir() string {
	if dir := os.Getenv("TEMPLATES_DIR"); dir != "" {
		return dir
	}
	return TemplatesDir
}

// LoadFeedback reads feedback from app's JSON file
func (s *FeedbackStore) LoadFeedback(appName string) ([]Feedback, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()

	feedbackPath := filepath.Join(GetAppsDir(), appName, "feedback.json")
	data, err := os.ReadFile(feedbackPath)
	if err != nil {
		if os.IsNotExist(err) {
			return []Feedback{}, nil
		}
		return nil, err
	}

	var feedbacks []Feedback
	if err := json.Unmarshal(data, &feedbacks); err != nil {
		return nil, err
	}
	return feedbacks, nil
}

// SaveFeedback writes feedback to app's JSON file
func (s *FeedbackStore) SaveFeedback(appName string, feedbacks []Feedback) error {
	s.mu.Lock()
	defer s.mu.Unlock()

	feedbackPath := filepath.Join(GetAppsDir(), appName, "feedback.json")
	data, err := json.MarshalIndent(feedbacks, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(feedbackPath, data, 0644)
}

// AddFeedback appends a new feedback entry
func (s *FeedbackStore) AddFeedback(appName string, fb Feedback) error {
	feedbacks, err := s.LoadFeedback(appName)
	if err != nil {
		return err
	}
	feedbacks = append(feedbacks, fb)
	return s.SaveFeedback(appName, feedbacks)
}

// ResetFeedback clears all feedback for an app
func (s *FeedbackStore) ResetFeedback(appName string) error {
	return s.SaveFeedback(appName, []Feedback{})
}

// ListApps returns all deployed apps
func ListApps() ([]AppConfig, error) {
	entries, err := os.ReadDir(GetAppsDir())
	if err != nil {
		if os.IsNotExist(err) {
			return []AppConfig{}, nil
		}
		return nil, err
	}

	var apps []AppConfig
	for _, entry := range entries {
		if !entry.IsDir() {
			continue
		}
		configPath := filepath.Join(GetAppsDir(), entry.Name(), "config.json")
		data, err := os.ReadFile(configPath)
		if err != nil {
			continue
		}
		var config AppConfig
		if err := json.Unmarshal(data, &config); err != nil {
			continue
		}
		apps = append(apps, config)
	}
	return apps, nil
}

// isLocalRequest checks if request is from local network
func isLocalRequest(r *http.Request) bool {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		host = r.RemoteAddr
	}

	ip := net.ParseIP(host)
	if ip == nil {
		return false
	}

	// Check for localhost
	if ip.IsLoopback() {
		return true
	}

	// Check for private network ranges
	privateRanges := []string{
		"10.0.0.0/8",
		"172.16.0.0/12",
		"192.168.0.0/16",
	}

	for _, cidr := range privateRanges {
		_, network, _ := net.ParseCIDR(cidr)
		if network.Contains(ip) {
			return true
		}
	}

	return false
}

// CORS middleware
func corsMiddleware(next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, DELETE, OPTIONS")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type")

		if r.Method == "OPTIONS" {
			w.WriteHeader(http.StatusOK)
			return
		}

		next(w, r)
	}
}

// API Handlers

// handleSubmitFeedback handles POST /api/{app}/feedback
func handleSubmitFeedback(w http.ResponseWriter, r *http.Request) {
	if r.Method != "POST" {
		http.Error(w, "Method not allowed", http.StatusMethodNotAllowed)
		return
	}

	// Extract app name from path: /api/{app}/feedback
	parts := strings.Split(strings.Trim(r.URL.Path, "/"), "/")
	if len(parts) < 3 {
		http.Error(w, "Invalid path", http.StatusBadRequest)
		return
	}
	appName := parts[1]

	// Verify app exists
	appDir := filepath.Join(GetAppsDir(), appName)
	if _, err := os.Stat(appDir); os.IsNotExist(err) {
		http.Error(w, "App not found", http.StatusNotFound)
		return
	}

	var fb Feedback
	if err := json.NewDecoder(r.Body).Decode(&fb); err != nil {
		http.Error(w, "Invalid JSON", http.StatusBadRequest)
		return
	}

	// Set server-side fields
	fb.ID = uuid.New().String()
	fb.Timestamp = time.Now().UTC().Format(time.RFC3339)
	fb.UserAgent = r.UserAgent()

	if err := store.AddFeedback(appName, fb); err != nil {
		log.Printf("Error saving feedback: %v", err)
		http.Error(w, "Failed to save feedback", http.StatusInternalServerError)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]string{
		"status": "ok",
		"id":     fb.ID,
	})
}

// handleGetFeedback handles GET /api/{app}/feedback (admin only)
func handleGetFeedback(w http.ResponseWriter, r *http.Request) {
	if r.Method != "GET" {
		http.Error(w, "Method not allowed", http.StatusMethodNotAllowed)
		return
	}

	// Extract app name from path
	parts := strings.Split(strings.Trim(r.URL.Path, "/"), "/")
	if len(parts) < 3 {
		http.Error(w, "Invalid path", http.StatusBadRequest)
		return
	}
	appName := parts[1]

	feedbacks, err := store.LoadFeedback(appName)
	if err != nil {
		log.Printf("Error loading feedback: %v", err)
		http.Error(w, "Failed to load feedback", http.StatusInternalServerError)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(feedbacks)
}

// handleDeleteFeedback handles DELETE /api/{app}/feedback (admin only)
func handleDeleteFeedback(w http.ResponseWriter, r *http.Request) {
	if r.Method != "DELETE" {
		http.Error(w, "Method not allowed", http.StatusMethodNotAllowed)
		return
	}

	// Extract app name from path
	parts := strings.Split(strings.Trim(r.URL.Path, "/"), "/")
	if len(parts) < 3 {
		http.Error(w, "Invalid path", http.StatusBadRequest)
		return
	}
	appName := parts[1]

	if err := store.ResetFeedback(appName); err != nil {
		log.Printf("Error resetting feedback: %v", err)
		http.Error(w, "Failed to reset feedback", http.StatusInternalServerError)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(map[string]string{"status": "ok"})
}

// handleExportCSV handles GET /api/{app}/feedback/export/csv (admin only)
func handleExportCSV(w http.ResponseWriter, r *http.Request) {
	// Extract app name from path
	parts := strings.Split(strings.Trim(r.URL.Path, "/"), "/")
	if len(parts) < 5 {
		http.Error(w, "Invalid path", http.StatusBadRequest)
		return
	}
	appName := parts[1]

	feedbacks, err := store.LoadFeedback(appName)
	if err != nil {
		http.Error(w, "Failed to load feedback", http.StatusInternalServerError)
		return
	}

	w.Header().Set("Content-Type", "text/csv")
	w.Header().Set("Content-Disposition", fmt.Sprintf("attachment; filename=%s-feedback.csv", appName))

	writer := csv.NewWriter(w)
	defer writer.Flush()

	// Write header
	writer.Write([]string{"ID", "Timestamp", "Screen", "Feedback", "Clicks", "UserAgent", "DeviceID", "FingerprintHash"})

	// Write data
	for _, fb := range feedbacks {
		clicksJSON, _ := json.Marshal(fb.Clicks)
		writer.Write([]string{
			fb.ID,
			fb.Timestamp,
			fb.Screen,
			fb.Feedback,
			string(clicksJSON),
			fb.UserAgent,
			fb.DeviceID,
			fb.FingerprintHash,
		})
	}
}

// handleListApps handles GET /api/apps (admin only)
func handleListApps(w http.ResponseWriter, r *http.Request) {
	apps, err := ListApps()
	if err != nil {
		http.Error(w, "Failed to list apps", http.StatusInternalServerError)
		return
	}

	w.Header().Set("Content-Type", "application/json")
	json.NewEncoder(w).Encode(apps)
}

// App Server (Port 3000) - serves wrapper + Flutter apps in local mode
func setupAppServer() *http.ServeMux {
	mux := http.NewServeMux()

	// API endpoints for feedback submission
	mux.HandleFunc("/api/", corsMiddleware(func(w http.ResponseWriter, r *http.Request) {
		path := r.URL.Path

		if strings.HasSuffix(path, "/feedback") {
			switch r.Method {
			case "POST":
				handleSubmitFeedback(w, r)
			case "GET":
				handleGetFeedback(w, r)
			case "DELETE":
				handleDeleteFeedback(w, r)
			default:
				http.Error(w, "Method not allowed", http.StatusMethodNotAllowed)
			}
			return
		}

		if strings.HasSuffix(path, "/feedback/export/csv") {
			handleExportCSV(w, r)
			return
		}

		http.Error(w, "Not found", http.StatusNotFound)
	}))

	// Serve templates (CSS, JS, assets)
	mux.Handle("/templates/", http.StripPrefix("/templates/",
		http.FileServer(http.Dir(GetTemplatesDir()))))

	// Serve app wrapper and Flutter content
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		path := strings.Trim(r.URL.Path, "/")
		parts := strings.SplitN(path, "/", 2)

		if len(parts) == 0 || parts[0] == "" {
			// Root path - list available apps
			apps, _ := ListApps()
			w.Header().Set("Content-Type", "text/html")
			fmt.Fprintf(w, "<html><head><title>App Feedback Host</title></head><body>")
			fmt.Fprintf(w, "<h1>Available Apps</h1><ul>")
			for _, app := range apps {
				fmt.Fprintf(w, `<li><a href="/%s/">%s</a></li>`, app.Name, app.Name)
			}
			fmt.Fprintf(w, "</ul></body></html>")
			return
		}

		appName := parts[0]
		appDir := filepath.Join(GetAppsDir(), appName)

		// Check if app exists
		if _, err := os.Stat(appDir); os.IsNotExist(err) {
			http.Error(w, "App not found", http.StatusNotFound)
			return
		}

		// Determine what to serve
		if len(parts) == 1 || parts[1] == "" {
			// Serve wrapper page
			wrapperPath := filepath.Join(GetTemplatesDir(), "wrapper.html")
			data, err := os.ReadFile(wrapperPath)
			if err != nil {
				http.Error(w, "Wrapper not found", http.StatusInternalServerError)
				return
			}
			// Inject app name
			content := strings.ReplaceAll(string(data), "{{APP_NAME}}", appName)
			w.Header().Set("Content-Type", "text/html")
			w.Write([]byte(content))
			return
		}

		// Check if requesting /app/* (Flutter content)
		if strings.HasPrefix(parts[1], "app/") || parts[1] == "app" {
			flutterPath := strings.TrimPrefix(parts[1], "app")
			flutterPath = strings.TrimPrefix(flutterPath, "/")
			if flutterPath == "" {
				flutterPath = "index.html"
			}

			filePath := filepath.Join(appDir, "web", flutterPath)

			// If file doesn't exist, serve index.html (SPA routing)
			if _, err := os.Stat(filePath); os.IsNotExist(err) {
				filePath = filepath.Join(appDir, "web", "index.html")
			}

			http.ServeFile(w, r, filePath)
			return
		}

		// Serve other static files from app's web directory
		filePath := filepath.Join(appDir, "web", parts[1])
		http.ServeFile(w, r, filePath)
	})

	return mux
}

// Admin Server (Port 8080) - local network only
func setupAdminServer() *http.ServeMux {
	mux := http.NewServeMux()

	// Local network check middleware
	localOnly := func(next http.HandlerFunc) http.HandlerFunc {
		return func(w http.ResponseWriter, r *http.Request) {
			if !isLocalRequest(r) {
				http.Error(w, "Forbidden - Admin access is local network only", http.StatusForbidden)
				return
			}
			next(w, r)
		}
	}

	// Admin API endpoints
	mux.HandleFunc("/api/apps", localOnly(handleListApps))

	mux.HandleFunc("/api/", localOnly(corsMiddleware(func(w http.ResponseWriter, r *http.Request) {
		path := r.URL.Path

		if strings.HasSuffix(path, "/feedback") {
			switch r.Method {
			case "GET":
				handleGetFeedback(w, r)
			case "DELETE":
				handleDeleteFeedback(w, r)
			default:
				http.Error(w, "Method not allowed", http.StatusMethodNotAllowed)
			}
			return
		}

		if strings.HasSuffix(path, "/feedback/export/csv") {
			handleExportCSV(w, r)
			return
		}

		http.Error(w, "Not found", http.StatusNotFound)
	})))

	// Serve admin dashboard
	adminDir := filepath.Join(GetTemplatesDir(), "..", "service", "admin")
	if dir := os.Getenv("ADMIN_DIR"); dir != "" {
		adminDir = dir
	}
	mux.Handle("/", http.FileServer(http.Dir(adminDir)))

	return mux
}

func main() {
	log.Println("Starting App Feedback Host...")
	log.Printf("Apps directory: %s", GetAppsDir())
	log.Printf("Templates directory: %s", GetTemplatesDir())

	// Create apps directory if it doesn't exist
	os.MkdirAll(GetAppsDir(), 0755)

	// Start app server on port 3000
	appServer := setupAppServer()
	go func() {
		log.Printf("App server starting on %s", AppPort)
		if err := http.ListenAndServe(AppPort, appServer); err != nil {
			log.Fatalf("App server failed: %v", err)
		}
	}()

	// Start admin server on port 8080
	adminServer := setupAdminServer()
	log.Printf("Admin server starting on %s (local network only)", AdminPort)
	if err := http.ListenAndServe(AdminPort, adminServer); err != nil {
		log.Fatalf("Admin server failed: %v", err)
	}
}
