/**
 * App Feedback Host - Wrapper Script
 * Handles communication with Flutter app and feedback submission
 */

(function() {
    'use strict';

    // Constants
    const DEVICE_ID_KEY = 'feedback_host_device_id';
    const MAX_CLICKS = 5;

    // State
    let currentScreen = 'Unknown';
    let recentClicks = [];
    let deviceId = null;
    let deviceFingerprint = null;

    /**
     * Generate a UUID v4
     */
    function generateUUID() {
        return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, function(c) {
            const r = Math.random() * 16 | 0;
            const v = c === 'x' ? r : (r & 0x3 | 0x8);
            return v.toString(16);
        });
    }

    /**
     * Get or create persistent device ID
     * Stores in both localStorage and cookie for redundancy
     */
    function getDeviceId() {
        // Try localStorage first
        let id = localStorage.getItem(DEVICE_ID_KEY);

        // Try cookie as backup
        if (!id) {
            const cookies = document.cookie.split(';');
            for (const cookie of cookies) {
                const [name, value] = cookie.trim().split('=');
                if (name === DEVICE_ID_KEY) {
                    id = value;
                    // Restore to localStorage
                    localStorage.setItem(DEVICE_ID_KEY, id);
                    break;
                }
            }
        }

        // Generate new ID if none exists
        if (!id) {
            id = generateUUID();
            localStorage.setItem(DEVICE_ID_KEY, id);
        }

        // Always update cookie (extends expiry)
        const expiry = new Date();
        expiry.setFullYear(expiry.getFullYear() + 2); // 2 year expiry
        document.cookie = `${DEVICE_ID_KEY}=${id};expires=${expiry.toUTCString()};path=/;SameSite=Lax`;

        return id;
    }

    /**
     * Collect device fingerprint for correlation
     * This helps identify the same device even if they clear storage
     */
    function getDeviceFingerprint() {
        const screen = window.screen;
        const nav = navigator;

        return {
            // Screen characteristics
            screenWidth: screen.width,
            screenHeight: screen.height,
            colorDepth: screen.colorDepth,
            pixelRatio: window.devicePixelRatio || 1,

            // Browser/platform info
            platform: nav.platform,
            language: nav.language,
            languages: nav.languages ? nav.languages.join(',') : nav.language,
            timezone: Intl.DateTimeFormat().resolvedOptions().timeZone,
            timezoneOffset: new Date().getTimezoneOffset(),

            // Hardware hints
            cores: nav.hardwareConcurrency || 'unknown',
            memory: nav.deviceMemory || 'unknown',
            touchPoints: nav.maxTouchPoints || 0,

            // Browser capabilities (creates a simple hash)
            features: [
                'localStorage' in window,
                'sessionStorage' in window,
                'indexedDB' in window,
                'WebSocket' in window,
                'Worker' in window,
            ].map(b => b ? '1' : '0').join('')
        };
    }

    /**
     * Create a simple hash of fingerprint for grouping
     */
    function hashFingerprint(fp) {
        const str = JSON.stringify(fp);
        let hash = 0;
        for (let i = 0; i < str.length; i++) {
            const char = str.charCodeAt(i);
            hash = ((hash << 5) - hash) + char;
            hash = hash & hash; // Convert to 32bit integer
        }
        return Math.abs(hash).toString(16).padStart(8, '0');
    }

    // DOM Elements
    const elements = {
        statusTime: document.getElementById('statusTime'),
        currentScreen: document.getElementById('currentScreen'),
        clicksGroup: document.getElementById('clicksGroup'),
        clicksList: document.getElementById('clicksList'),
        feedbackForm: document.getElementById('feedbackForm'),
        feedbackText: document.getElementById('feedbackText'),
        submitBtn: document.getElementById('submitBtn'),
        btnText: document.querySelector('.btn-text'),
        btnLoading: document.querySelector('.btn-loading'),
        successMessage: document.getElementById('successMessage'),
        errorMessage: document.getElementById('errorMessage'),
        errorText: document.getElementById('errorText'),
        feedbackCount: document.getElementById('feedbackCount'),
        appFrame: document.getElementById('appFrame')
    };

    /**
     * Update status bar time
     */
    function updateStatusTime() {
        const now = new Date();
        const hours = now.getHours();
        const minutes = now.getMinutes().toString().padStart(2, '0');
        const displayHours = hours % 12 || 12;
        elements.statusTime.textContent = `${displayHours}:${minutes}`;
    }

    /**
     * Update current screen display
     */
    function updateCurrentScreen(screenName) {
        currentScreen = screenName || 'Unknown';
        elements.currentScreen.textContent = currentScreen;
        elements.currentScreen.classList.add('screen-updated');
        setTimeout(() => {
            elements.currentScreen.classList.remove('screen-updated');
        }, 300);
    }

    /**
     * Add a click to the recent clicks list
     */
    function addClick(clickData) {
        const click = {
            element: clickData.element || 'Unknown element',
            timestamp: new Date().toLocaleTimeString()
        };

        recentClicks.push(click);
        if (recentClicks.length > MAX_CLICKS) {
            recentClicks.shift();
        }

        renderClicks();
    }

    /**
     * Render the clicks list
     */
    function renderClicks() {
        if (recentClicks.length === 0) {
            elements.clicksGroup.style.display = 'none';
            return;
        }

        elements.clicksGroup.style.display = 'block';
        elements.clicksList.innerHTML = recentClicks
            .map((click, index) => `
                <div class="click-item">
                    <span class="click-number">${index + 1}</span>
                    <span class="click-text">${escapeHtml(click.element)}</span>
                    <span class="click-time">${click.timestamp}</span>
                </div>
            `)
            .join('');
    }

    /**
     * Handle messages from Flutter app
     */
    function handleAppMessage(event) {
        // Verify message origin (same origin in local mode)
        const data = event.data;

        if (!data || typeof data !== 'object') {
            return;
        }

        switch (data.type) {
            case 'routeChange':
                updateCurrentScreen(data.screen || data.route);
                break;

            case 'click':
                addClick(data);
                break;

            case 'ready':
                console.log('Flutter app is ready');
                elements.currentScreen.textContent = data.initialScreen || 'App loaded';
                break;

            default:
                // Ignore unknown message types
                break;
        }
    }

    /**
     * Submit feedback to the server
     */
    async function submitFeedback(feedbackText) {
        const payload = {
            screen: currentScreen,
            feedback: feedbackText,
            clicks: recentClicks.map(c => ({
                element: c.element,
                timestamp: c.timestamp
            })),
            // Device identification for tracking repeat testers
            deviceId: deviceId,
            fingerprintHash: hashFingerprint(deviceFingerprint),
            fingerprint: deviceFingerprint
        };

        const response = await fetch(`/api/${APP_NAME}/feedback`, {
            method: 'POST',
            headers: {
                'Content-Type': 'application/json'
            },
            body: JSON.stringify(payload)
        });

        if (!response.ok) {
            throw new Error(`Server returned ${response.status}`);
        }

        return response.json();
    }

    /**
     * Show success toast
     */
    function showSuccessToast() {
        elements.successMessage.classList.add('show');
        setTimeout(() => {
            elements.successMessage.classList.remove('show');
        }, 4000);
    }

    /**
     * Show error toast
     */
    function showErrorToast(message) {
        if (message) {
            elements.errorText.textContent = message;
        }
        elements.errorMessage.classList.add('show');
        setTimeout(() => {
            elements.errorMessage.classList.remove('show');
        }, 5000);
    }

    /**
     * Handle form submission
     */
    async function handleSubmit(event) {
        event.preventDefault();

        const feedbackText = elements.feedbackText.value.trim();
        if (!feedbackText) {
            return;
        }

        // Show loading state
        elements.submitBtn.disabled = true;
        elements.btnText.style.display = 'none';
        elements.btnLoading.style.display = 'flex';

        try {
            await submitFeedback(feedbackText);

            // Show success
            showSuccessToast();
            elements.feedbackText.value = '';

            // Clear clicks after successful submission
            recentClicks = [];
            renderClicks();

            // Update feedback count
            loadFeedbackCount();

        } catch (error) {
            console.error('Failed to submit feedback:', error);
            showErrorToast('Failed to submit feedback. Please try again.');
        } finally {
            // Reset button state
            elements.submitBtn.disabled = false;
            elements.btnText.style.display = 'flex';
            elements.btnLoading.style.display = 'none';
        }
    }

    /**
     * Load and display feedback count
     */
    async function loadFeedbackCount() {
        try {
            const response = await fetch(`/api/${APP_NAME}/feedback`);
            if (response.ok) {
                const feedbacks = await response.json();
                const count = feedbacks.length;
                const countSpan = elements.feedbackCount.querySelector('.count');
                if (countSpan) {
                    countSpan.textContent = count;
                }
                // Update the text after the count
                elements.feedbackCount.innerHTML = `<span class="count">${count}</span> ${count === 1 ? 'entry' : 'entries'} collected`;
            }
        } catch (error) {
            // Silently fail - count is not critical
            console.log('Could not load feedback count');
        }
    }

    /**
     * Escape HTML to prevent XSS
     */
    function escapeHtml(text) {
        const div = document.createElement('div');
        div.textContent = text;
        return div.innerHTML;
    }

    /**
     * Initialize the wrapper
     */
    function init() {
        // Initialize device identification (persistent across sessions)
        deviceId = getDeviceId();
        deviceFingerprint = getDeviceFingerprint();
        console.log('Device ID:', deviceId);
        console.log('Fingerprint hash:', hashFingerprint(deviceFingerprint));

        // Update time immediately and every minute
        updateStatusTime();
        setInterval(updateStatusTime, 60000);

        // Listen for messages from Flutter app
        window.addEventListener('message', handleAppMessage);

        // Handle form submission
        elements.feedbackForm.addEventListener('submit', handleSubmit);

        // Load initial feedback count
        loadFeedbackCount();

        // Handle iframe load
        elements.appFrame.addEventListener('load', () => {
            console.log('App frame loaded');
        });

        // Handle iframe errors
        elements.appFrame.addEventListener('error', () => {
            elements.currentScreen.textContent = 'Failed to load app';
        });

        console.log('Feedback wrapper initialized for app:', APP_NAME);
    }

    // Start when DOM is ready
    if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', init);
    } else {
        init();
    }

})();
