/**
 * App Feedback Host - Admin Dashboard
 */

(function() {
    'use strict';

    // State
    let apps = [];
    let selectedApp = null;
    let feedbackData = [];

    // DOM Elements
    const elements = {
        appList: document.getElementById('appList'),
        refreshApps: document.getElementById('refreshApps'),
        emptyState: document.getElementById('emptyState'),
        feedbackView: document.getElementById('feedbackView'),
        selectedAppName: document.getElementById('selectedAppName'),
        feedbackCountHeader: document.getElementById('feedbackCountHeader'),
        screenFilter: document.getElementById('screenFilter'),
        sortOrder: document.getElementById('sortOrder'),
        feedbackList: document.getElementById('feedbackList'),
        exportCSV: document.getElementById('exportCSV'),
        exportJSON: document.getElementById('exportJSON'),
        resetFeedback: document.getElementById('resetFeedback'),
        resetModal: document.getElementById('resetModal'),
        resetAppName: document.getElementById('resetAppName'),
        cancelReset: document.getElementById('cancelReset'),
        confirmReset: document.getElementById('confirmReset')
    };

    /**
     * Fetch list of deployed apps
     */
    async function loadApps() {
        try {
            const response = await fetch('/api/apps');
            if (!response.ok) throw new Error('Failed to load apps');
            apps = await response.json();
            renderAppList();
        } catch (error) {
            console.error('Failed to load apps:', error);
            elements.appList.innerHTML = '<li class="app-item loading">Failed to load apps</li>';
        }
    }

    /**
     * Render the app list in sidebar
     */
    function renderAppList() {
        if (!apps || apps.length === 0) {
            elements.appList.innerHTML = '<li class="app-item loading">No apps deployed</li>';
            return;
        }

        elements.appList.innerHTML = apps.map(app => `
            <li class="app-item${selectedApp === app.name ? ' active' : ''}" data-app="${app.name}">
                ${escapeHtml(app.name)}
            </li>
        `).join('');

        // Add click handlers
        elements.appList.querySelectorAll('.app-item').forEach(item => {
            item.addEventListener('click', () => selectApp(item.dataset.app));
        });
    }

    /**
     * Select an app and load its feedback
     */
    async function selectApp(appName) {
        selectedApp = appName;
        renderAppList();

        elements.emptyState.style.display = 'none';
        elements.feedbackView.style.display = 'block';
        elements.selectedAppName.textContent = appName;

        await loadFeedback(appName);
    }

    /**
     * Load feedback for selected app
     */
    async function loadFeedback(appName) {
        try {
            const response = await fetch(`/api/${appName}/feedback`);
            if (!response.ok) throw new Error('Failed to load feedback');
            feedbackData = await response.json();
            updateScreenFilter();
            renderFeedback();
        } catch (error) {
            console.error('Failed to load feedback:', error);
            feedbackData = [];
            renderFeedback();
        }
    }

    /**
     * Update screen filter dropdown
     */
    function updateScreenFilter() {
        const screens = [...new Set(feedbackData.map(f => f.screen))].sort();
        elements.screenFilter.innerHTML = '<option value="">All screens</option>' +
            screens.map(s => `<option value="${escapeHtml(s)}">${escapeHtml(s)}</option>`).join('');
    }

    /**
     * Get filtered and sorted feedback
     */
    function getFilteredFeedback() {
        let filtered = [...feedbackData];

        // Apply screen filter
        const screenFilter = elements.screenFilter.value;
        if (screenFilter) {
            filtered = filtered.filter(f => f.screen === screenFilter);
        }

        // Apply sort
        const sortOrder = elements.sortOrder.value;
        switch (sortOrder) {
            case 'oldest':
                filtered.sort((a, b) => new Date(a.timestamp) - new Date(b.timestamp));
                break;
            case 'screen':
                filtered.sort((a, b) => a.screen.localeCompare(b.screen));
                break;
            case 'newest':
            default:
                filtered.sort((a, b) => new Date(b.timestamp) - new Date(a.timestamp));
                break;
        }

        return filtered;
    }

    /**
     * Render feedback list
     */
    function renderFeedback() {
        const filtered = getFilteredFeedback();
        const total = feedbackData.length;
        const showing = filtered.length;

        elements.feedbackCountHeader.textContent = showing === total
            ? `${total} feedback item${total !== 1 ? 's' : ''}`
            : `Showing ${showing} of ${total} items`;

        if (filtered.length === 0) {
            elements.feedbackList.innerHTML = `
                <div class="no-feedback">
                    <svg class="no-feedback-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5">
                        <path d="M9 5H7a2 2 0 00-2 2v12a2 2 0 002 2h10a2 2 0 002-2V7a2 2 0 00-2-2h-2M9 5a2 2 0 002 2h2a2 2 0 002-2M9 5a2 2 0 012-2h2a2 2 0 012 2"/>
                    </svg>
                    <p>No feedback yet for this app.</p>
                </div>
            `;
            return;
        }

        elements.feedbackList.innerHTML = filtered.map(fb => {
            const date = new Date(fb.timestamp);
            const formattedDate = date.toLocaleDateString('en-US', {
                month: 'short',
                day: 'numeric',
                year: 'numeric'
            });
            const formattedTime = date.toLocaleTimeString('en-US', {
                hour: 'numeric',
                minute: '2-digit'
            });

            let clicksHtml = '';
            if (fb.clicks && fb.clicks.length > 0) {
                clicksHtml = `
                    <div class="clicks-section">
                        <div class="clicks-title">Click Trail</div>
                        <div class="clicks-trail">
                            ${fb.clicks.map(c => `
                                <span class="click-chip">${escapeHtml(c.element)}</span>
                            `).join('')}
                        </div>
                    </div>
                `;
            }

            // Format device ID for display (shortened)
            const shortDeviceId = fb.deviceId ? fb.deviceId.substring(0, 8) + '...' : 'Unknown';
            const fullDeviceId = fb.deviceId || 'Unknown';

            return `
                <div class="feedback-card">
                    <div class="card-header">
                        <div class="screen-name">
                            <span class="screen-badge">${escapeHtml(fb.screen)}</span>
                        </div>
                        <span class="timestamp">${formattedDate} at ${formattedTime}</span>
                    </div>
                    <div class="card-body">
                        <p class="feedback-text">${escapeHtml(fb.feedback)}</p>
                        ${clicksHtml}
                    </div>
                    <div class="card-footer">
                        <span class="device-id" title="Device: ${escapeHtml(fullDeviceId)}">
                            <svg class="device-icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" width="14" height="14">
                                <rect x="5" y="2" width="14" height="20" rx="2" ry="2"/>
                                <line x1="12" y1="18" x2="12" y2="18"/>
                            </svg>
                            ${escapeHtml(shortDeviceId)}
                        </span>
                        <span class="feedback-id">ID: ${fb.id.substring(0, 8)}...</span>
                    </div>
                </div>
            `;
        }).join('');
    }

    /**
     * Export feedback as CSV
     */
    function exportCSV() {
        if (!selectedApp) return;

        // Trigger download
        window.location.href = `/api/${selectedApp}/feedback/export/csv`;
    }

    /**
     * Export feedback as JSON
     */
    function exportJSON() {
        if (!selectedApp || feedbackData.length === 0) return;

        const dataStr = JSON.stringify(feedbackData, null, 2);
        const blob = new Blob([dataStr], { type: 'application/json' });
        const url = URL.createObjectURL(blob);

        const a = document.createElement('a');
        a.href = url;
        a.download = `${selectedApp}-feedback.json`;
        document.body.appendChild(a);
        a.click();
        document.body.removeChild(a);
        URL.revokeObjectURL(url);
    }

    /**
     * Show reset confirmation modal
     */
    function showResetModal() {
        if (!selectedApp) return;
        elements.resetAppName.textContent = selectedApp;
        elements.resetModal.style.display = 'flex';
    }

    /**
     * Hide reset modal
     */
    function hideResetModal() {
        elements.resetModal.style.display = 'none';
    }

    /**
     * Confirm and reset feedback
     */
    async function confirmReset() {
        if (!selectedApp) return;

        try {
            const response = await fetch(`/api/${selectedApp}/feedback`, {
                method: 'DELETE'
            });

            if (!response.ok) throw new Error('Failed to reset');

            hideResetModal();
            await loadFeedback(selectedApp);
        } catch (error) {
            console.error('Failed to reset feedback:', error);
            alert('Failed to reset feedback. Please try again.');
        }
    }

    /**
     * Escape HTML to prevent XSS
     */
    function escapeHtml(text) {
        if (!text) return '';
        const div = document.createElement('div');
        div.textContent = text;
        return div.innerHTML;
    }

    /**
     * Initialize event listeners
     */
    function initEventListeners() {
        elements.refreshApps.addEventListener('click', loadApps);
        elements.screenFilter.addEventListener('change', renderFeedback);
        elements.sortOrder.addEventListener('change', renderFeedback);
        elements.exportCSV.addEventListener('click', exportCSV);
        elements.exportJSON.addEventListener('click', exportJSON);
        elements.resetFeedback.addEventListener('click', showResetModal);
        elements.cancelReset.addEventListener('click', hideResetModal);
        elements.confirmReset.addEventListener('click', confirmReset);

        // Close modal on overlay click
        elements.resetModal.addEventListener('click', (e) => {
            if (e.target === elements.resetModal) {
                hideResetModal();
            }
        });

        // Keyboard shortcuts
        document.addEventListener('keydown', (e) => {
            if (e.key === 'Escape') {
                hideResetModal();
            }
        });
    }

    /**
     * Initialize the admin dashboard
     */
    function init() {
        initEventListeners();
        loadApps();
        console.log('Admin dashboard initialized');
    }

    // Start when DOM is ready
    if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', init);
    } else {
        init();
    }

})();
